import argparse
import json
import dggal
from dggal import (
    Application,
    pydggal_setup,
    GeoExtent,
    GeoPoint,
    Array,
    DGGRS,
)
from shapely.geometry import shape, box, Polygon, MultiPolygon, mapping
from shapely.ops import unary_union
from shapely.validation import make_valid
from shapely.prepared import prep
from shapely.affinity import translate

# Initialize DGGAL runtime
app = Application(appGlobals=globals())
pydggal_setup(app)

EXCLUDED_DGGRS = {"GPP3H", "BCTA3H", "RI7H_Z7"}
ABSTRACT_PREFIXES = ("RhombicIcosahedral",)


def discover_dggrs_classes() -> dict[str, type[DGGRS]]:
    """Discover all usable concrete DGGRS subclasses exposed by dggal."""
    dggrs_map = {}
    for name, obj in vars(dggal).items():
        if (
            isinstance(obj, type)
            and issubclass(obj, DGGRS)
            and obj is not DGGRS
            and name not in EXCLUDED_DGGRS
            and not name.startswith(ABSTRACT_PREFIXES)
        ):
            dggrs_map[name] = obj
    return dict(sorted(dggrs_map.items()))

DGGRS_MAP = discover_dggrs_classes()

WEST_HEMI = box(-180.0, -90.0, 180.0, 90.0)
EAST_WRAP = box(180.0, -90.0, 360.0, 90.0)
WEST_WRAP = box(-360.0, -90.0, -180.0, 90.0)


def get_zone_wgs84_bbox(dggrs, zone):
    """Retrieve the zone's bounding box in WGS84, splitting across the antimeridian if needed."""
    ext = GeoExtent()
    dggrs.getZoneWGS84Extent(zone, ext)
    minx, miny = float(ext.ll.lon), float(ext.ll.lat)
    maxx, maxy = float(ext.ur.lon), float(ext.ur.lat)

    if minx > maxx:
        return MultiPolygon([
            box(minx, miny, 180.0, maxy),
            box(-180.0, miny, maxx, maxy),
        ])
    return box(minx, miny, maxx, maxy)

def split_antimeridian_polygon(coords: list):
    """Unwrap longitudes across +/-180 and split into a valid WGS84 Polygon or MultiPolygon."""
    if not coords:
        return Polygon()

    unwrapped = [coords[0]]
    for lon, lat in coords[1:]:
        prev_lon = unwrapped[-1][0]
        diff = lon - prev_lon
        if diff > 180.0:
            lon -= 360.0
        elif diff < -180.0:
            lon += 360.0
        unwrapped.append((lon, lat))

    if unwrapped[0] != unwrapped[-1]:
        unwrapped.append(unwrapped[0])

    poly = Polygon(unwrapped)
    if not poly.is_valid:
        poly = make_valid(poly)

    minx, _, maxx, _ = poly.bounds
    if minx >= -180.0 and maxx <= 180.0:
        return poly

    parts = []
    main_part = poly.intersection(WEST_HEMI)
    if not main_part.is_empty:
        parts.append(main_part)

    if maxx > 180.0:
        east_part = poly.intersection(EAST_WRAP)
        if not east_part.is_empty:
            parts.append(translate(east_part, xoff=-360.0))

    if minx < -180.0:
        west_part = poly.intersection(WEST_WRAP)
        if not west_part.is_empty:
            parts.append(translate(west_part, xoff=360.0))

    return unary_union(parts) if parts else poly

def rasterize_geometry(dggrs, target_geom, target_level: int) -> list:
    """
    Hierarchically rasterize a Shapely geometry into DGGRS zones using WGS84 extents.
    """
    prepared_geom = prep(target_geom)

    # Step B: List all zones at level 0 across the whole world
    whole_world = GeoExtent(GeoPoint(-90.0, -180.0), GeoPoint(90.0, 180.0))
    current_zones = list(dggrs.listZones(0, whole_world))

    for level in range(target_level + 1):
        surviving_zones = []

        # Steps C & D: Check zone WGS84 bbox intersection and drop non-intersecting zones
        for zone in current_zones:
            zone_box = get_zone_wgs84_bbox(dggrs, zone)
            if prepared_geom.intersects(zone_box):
                surviving_zones.append(zone)

        if level == target_level:
            return surviving_zones

        # Step E: Fetch children for the next level (deduplicated via dict keyed by int(child))
        next_zones = {}
        for zone in surviving_zones:
            children = dggrs.getZoneChildren(zone)
            if children:
                for child in children:
                    next_zones[int(child)] = child

        current_zones = list(next_zones.values())

    return []

def compact_zone_list(dggrs, zones: list) -> list:
    """Compact a list of DGGRSZone instances using DGGAL."""
    if not zones:
        return zones
    zone_array = Array("<DGGRSZone>")
    for z in zones:
        zone_array.add(z)
    dggrs.compactZones(zone_array)
    return list(zone_array)


def extract_feature_id(feat: dict, index: int, id_field: str | None = None):
    """Resolve a feature ID from top-level 'id', a specified property, common ID keys, or index."""
    props = feat.get("properties") or {}
    if id_field and id_field in props and props[id_field] is not None:
        return props[id_field]
    if feat.get("id") is not None:
        return feat["id"]
    for key in ("id", "ID", "ADM0_A3", "ISO_A3", "name", "NAME"):
        if key in props and props[key] is not None:
            return props[key]
    return index


def parse_filters(filter_args: list[str] | None) -> list[tuple[str, str]]:
    """Parse ['key=value', ...] arguments, stripping optional surrounding quotes on values."""
    if not filter_args:
        return []
    filters = []
    for item in filter_args:
        if "=" not in item:
            raise ValueError(f"Invalid --filter format '{item}'. Expected key=value.")
        key, val = item.split("=", 1)
        val = val.strip()
        if len(val) >= 2 and val == val[-1] and val in ("'", '"'):
            val = val[1:-1]
        filters.append((key.strip(), val))
    return filters


def feature_matches_filters(feat: dict, filters: list[tuple[str, str]]) -> bool:
    """Return True if the feature matches all key=value attribute filters."""
    if not filters:
        return True
    props = feat.get("properties") or {}
    for key, expected in filters:
        if key == "id" and feat.get("id") is not None and str(feat["id"]) == expected:
            continue
        if key not in props or str(props[key]) != expected:
            return False
    return True


def zones_to_geojson(
    dggrs, zone_records: list[tuple], geometry_mode: str = "vertices"
) -> dict:
    """Convert (zone, feature_id) records into a WGS84 GeoJSON FeatureCollection."""
    features = []
    geom_cache = {}

    for zone, feature_id in zone_records:
        z_int = int(zone)
        zone_id = dggrs.getZoneTextID(zone)

        # Cache zone geometry in case boundary zones overlap multiple features
        if z_int not in geom_cache:
            if geometry_mode == "extent":
                geom_cache[z_int] = mapping(get_zone_wgs84_bbox(dggrs, zone))
            else:
                verts = dggrs.getZoneRefinedWGS84Vertices(zone, 0)
                coords = [(float(v.lon), float(v.lat)) for v in verts]
                geom_cache[z_int] = mapping(split_antimeridian_polygon(coords))

        props = {
            "zone_id": zone_id,
            "zone_int": z_int,
            "level": dggrs.getZoneLevel(zone),
        }
        if feature_id is not None:
            props["feature_id"] = feature_id

        features.append(
            {
                "type": "Feature",
                "id": f"{feature_id}:{zone_id}" if feature_id is not None else zone_id,
                "properties": props,
                "geometry": geom_cache[z_int],
            }
        )

    return {"type": "FeatureCollection", "features": features}


def main():
    parser = argparse.ArgumentParser(
        description="Rasterize a GeoJSON FeatureCollection to DGGS zones using DGGAL."
    )
    parser.add_argument("input_geojson", help="Path to input GeoJSON file (WGS84)")
    parser.add_argument("output_file", help="Path to output JSON or GeoJSON file")
    parser.add_argument(
        "--dggrs",
        choices=DGGRS_MAP.keys(),
        default="HEALPix",
        help="DGGRS implementation (default: HEALPix)",
    )
    parser.add_argument(
        "--level", type=int, default=4, help="Target refinement level (default: 4)"
    )
    parser.add_argument(
        "--compact", action="store_true", help="Compact the resulting zones"
    )
    parser.add_argument(
        "--union",
        action="store_true",
        help="Union all input geometries before rasterizing (drops feature_id)",
    )
    parser.add_argument(
        "--id-field",
        default=None,
        help="Property name to use as feature_id (e.g., ADM0_A3 or NAME)",
    )
    parser.add_argument(
        "--filter",
        action="append",
        default=None,
        help="Filter features by attribute, e.g. --filter=name='Japan' (can be repeated)",
    )
    parser.add_argument(
        "--output-type",
        choices=["geojson", "text-ids", "int-ids"],
        default="geojson",
        help="Output type: 'geojson' (default), 'text-ids', or 'int-ids' (64-bit integers)",
    )
    parser.add_argument(
        "--geometry-mode",
        choices=["vertices", "extent"],
        default="vertices",
        help="GeoJSON geometry representation: 'vertices' (zone polygon, default) or 'extent' (WGS84 bbox)",
    )
    args = parser.parse_args()

    filters = parse_filters(args.filter)

    # Load, filter, and repair input geometries
    with open(args.input_geojson, "r", encoding="utf-8") as f:
        fc = json.load(f)

    valid_features = []
    for idx, feat in enumerate(fc.get("features", [])):
        if not feature_matches_filters(feat, filters):
            continue
        if feat.get("geometry"):
            g = shape(feat["geometry"])
            if not g.is_valid:
                g = make_valid(g)
            fid = extract_feature_id(feat, idx, args.id_field)
            valid_features.append((fid, g))

    dggrs = DGGRS_MAP[args.dggrs]()

    # Build list of (DGGRSZone, feature_id) records
    zone_records = []
    if args.union:
        merged_geom = unary_union([g for _, g in valid_features]) if valid_features else Polygon()
        zones = rasterize_geometry(dggrs, merged_geom, args.level) if not merged_geom.is_empty else []
        if args.compact:
            zones = compact_zone_list(dggrs, zones)
        zone_records = [(z, None) for z in zones]
    else:
        for fid, geom in valid_features:
            zones = rasterize_geometry(dggrs, geom, args.level)
            if args.compact:
                zones = compact_zone_list(dggrs, zones)
            zone_records.extend((z, fid) for z in zones)

    # Serialize output based on --output-type
    if args.output_type == "text-ids":
        if args.union:
            output_data = [dggrs.getZoneTextID(z) for z, _ in zone_records]
        else:
            output_data = [
                {"feature_id": fid, "zone_id": dggrs.getZoneTextID(z)}
                for z, fid in zone_records
            ]
    elif args.output_type == "int-ids":
        if args.union:
            output_data = [int(z) for z, _ in zone_records]
        else:
            output_data = [
                {"feature_id": fid, "zone_int": int(z)}
                for z, fid in zone_records
            ]
    else:
        output_data = zones_to_geojson(dggrs, zone_records, args.geometry_mode)

    with open(args.output_file, "w", encoding="utf-8") as f:
        json.dump(output_data, f, indent=2)

    print(f"Wrote {len(zone_records)} zone records to {args.output_file}")


if __name__ == "__main__":
    main()
