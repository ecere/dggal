#!/usr/bin/env python3
# raster.py
# Streaming, multiprocessing rasterizer for DGGS packages
# - Parent creates shared memory for zone grid and output buffer
# - Parent pre-fills the zone grid
# - Parent submits one task per package; each worker re-creates a lightweight
#   DGGSDataStore from a small config and iterates roots lazily
# - Workers map shared memory by name and write into the shared output buffer

from __future__ import annotations
from dggal import *
import dggal

try:
   from dggsStore.store import DGGSDataStore, iter_packages
except(ImportError):
   from ..dggsStore.store import DGGSDataStore, iter_packages

import time
import math
import logging
from concurrent.futures import ProcessPoolExecutor, as_completed
from typing import Tuple, Dict, List, Iterator

import numpy as np
import rasterio
from rasterio.transform import from_origin
import os

from .rasterZoneGrid import create_shared_zone_grid, prefill_zone_grid
try:
   from multiprocessing import shared_memory as _shm # NOTE: This requires Python 3.8+
except ImportError:
    try:
        import shared_memory
        _shm = shared_memory
    except ImportError:
        raise ImportError("Please run 'pip install shared-memory38' for Python 3.7 support.")

# FFI handle
dggal_ffi = dggal.ffi

# logging
logging.basicConfig(level=logging.INFO, format="%(levelname)s:%(message)s")
logger = logging.getLogger(__name__)

# geometry helpers
def compute_store_extent(
   store: DGGSDataStore,
   root_level: int,
   bbox: Optional[Tuple[float, float, float, float]] = None,
   wrap_antimeridian: bool = False
) -> Tuple[float, float, float, float]:
   if bbox is not None:
      min_lat, min_lon, max_lat, max_lon = bbox
      if max_lon < min_lon:
         if wrap_antimeridian:
            min_lon, max_lon = -180.0, 180.0
         else:
            max_lon += 360.0
      logger.info("compute_store_extent using explicit bbox=(%.6f, %.6f, %.6f, %.6f)", min_lat, min_lon, max_lat, max_lon)
      return (min_lat, min_lon, max_lat, max_lon)

   dggrs = store.dggrs
   min_lat, max_lat = 90.0, -90.0
   std_min_lon, std_max_lon = 180.0, -180.0
   am_min_lon, am_max_lon = 360.0, 0.0
   has_antimeridian = False
   has_prime_meridian = False
   found = False
   pkgs_checked = 0
   pkgs_existing = 0
   roots_found = 0
   ext = GeoExtent()

   for pkg_path, base_zone_id, _ancestors in iter_packages(store, root_level):
      pkgs_checked += 1
      if not os.path.exists(pkg_path):
         continue
      pkgs_existing += 1
      base_zone = DGGRSZone(base_zone_id)
      for rz in store.iter_roots_for_base(base_zone, root_level, up_to=False):
         if store.read_and_decode_zone_blob(pkg_path, rz) is None:
            continue
         dggrs.getZoneWGS84Extent(rz, ext)
         ll_lon = float(ext.ll.lon)
         ur_lon = float(ext.ur.lon)
         ll_lat = float(ext.ll.lat)
         ur_lat = float(ext.ur.lat)

         if ur_lat >= 89.9 or ll_lat <= -89.9:
            has_antimeridian = True
            has_prime_meridian = True
            std_min_lon, std_max_lon = -180.0, 180.0
         elif ur_lon < ll_lon:
            has_antimeridian = True
            std_min_lon, std_max_lon = -180.0, 180.0
            am_min_lon = min(am_min_lon, ll_lon)
            am_max_lon = max(am_max_lon, ur_lon + 360.0)
         else:
            if ll_lon < 0.0 and ur_lon > 0.0:
               has_prime_meridian = True
            std_min_lon = min(std_min_lon, ll_lon)
            std_max_lon = max(std_max_lon, ur_lon)
            ll_360 = ll_lon + 360.0 if ll_lon < 0.0 else ll_lon
            ur_360 = ur_lon + 360.0 if ur_lon < 0.0 else ur_lon
            am_min_lon = min(am_min_lon, ll_360)
            am_max_lon = max(am_max_lon, ur_360)

         min_lat = min(min_lat, ll_lat)
         max_lat = max(max_lat, ur_lat)
         found = True
         roots_found += 1

   if not found:
      return (-90.0, -180.0, 90.0, 180.0)

   use_shifted = has_antimeridian and not has_prime_meridian and not wrap_antimeridian
   if use_shifted:
      min_lon, max_lon = am_min_lon, am_max_lon
   else:
      min_lon, max_lon = std_min_lon, std_max_lon

   min_lat = -90.0 if abs(min_lat + 90.0) < 1e-9 else max(-90.0, min_lat)
   max_lat = 90.0 if abs(max_lat - 90.0) < 1e-9 else min(90.0, max_lat)
   if not use_shifted:
      min_lon = -180.0 if abs(min_lon + 180.0) < 1e-9 else max(-180.0, min_lon)
      max_lon = 180.0 if abs(max_lon - 180.0) < 1e-9 else min(180.0, max_lon)

   logger.info(
      "compute_store_extent root_level=%d pkgs_checked=%d pkgs_existing=%d roots_found=%d extent=(%.6f, %.6f, %.6f, %.6f)",
      root_level, pkgs_checked, pkgs_existing, roots_found, min_lat, min_lon, max_lat, max_lon
   )
   return (min_lat, min_lon, max_lat, max_lon)

def compute_raster_dimensions(dggrs, level: int, extent: Tuple[float, float, float, float]) -> Tuple[float, float, int, int, object]:
   min_lat, min_lon, max_lat, max_lon = extent
   span_lon = max_lon - min_lon
   span_lat = max_lat - min_lat
   meters_per_subzone = dggrs.getMetersPerSubZoneFromLevel(level, 0)
   meters_per_degree = 111319.49079327358
   approx_deg = meters_per_subzone / meters_per_degree

   if abs(span_lon - 2.0 * span_lat) < 1e-9:
      height = max(1, int(math.ceil(span_lat / approx_deg)))
      width = height * 2
      deg_per_pixel = span_lon / width
   else:
      width = max(1, int(math.ceil(span_lon / approx_deg)))
      height = max(1, int(math.ceil(span_lat / approx_deg)))
      deg_per_pixel = min(span_lon / width, span_lat / height)
      if abs(span_lon - 360.0) < 1e-9:
         deg_per_pixel = span_lon / width
         height = min(height, int(math.floor(span_lat / deg_per_pixel)))
         height = max(1, height)

   transform = from_origin(min_lon, max_lat, deg_per_pixel, deg_per_pixel)
   return meters_per_subzone, deg_per_pixel, width, height, transform

def _lon_ranges_for_extent(min_lon: float, max_lon: float) -> List[Tuple[float, float]]:
   if max_lon > 180.0:
      max_lon -= 360.0
   if (max_lon - min_lon) >= 360.0 - 1e-9:
      return [(-180.0, 180.0)]
   if max_lon < min_lon:
      return [(min_lon, 180.0), (-180.0, max_lon)]
   return [(min_lon, max_lon)]

def prepare_root(store: DGGSDataStore, dggrs, pkg_path: str, zone: DGGRSZone,
   depth: int, deg_per_pixel: float, width: int, height: int, nodata: float,
   fields: List[str], origin_lat: float = 90.0
   ) -> Tuple[Dict[str, np.ndarray], np.ndarray, Dict[int,int], List[Tuple[float,float]], int, int, float]:
   t0 = time.time()
   decoded = store.read_and_decode_zone_blob(pkg_path, zone)
   if decoded is None:
      #if not os.path.exists(pkg_path):
      #   print("WARNING: reading from non-existing package", pkg_path)
      #else:
      #   print("WARNING: failure to read or decode blob for zone", dggrs.getZoneTextID(zone), "in package", pkg_path)
      return None, None, None, None, None, None, None
   decode_s = time.time() - t0

   # Build a dict of field -> numpy array for the requested depth
   values_map: Dict[str, np.ndarray] = {}
   for field in fields:
      values = decoded["values"].get(field)
      chosen = next((e for e in values if int(e["depth"]) == depth), None) if values is not None else None
      if chosen is None:
         values_map[field] = np.full(0, nodata, dtype=np.float64)
         continue
      raw = list(chosen["data"])
      values_map[field] = np.array([nodata if v is None else float(v) for v in raw],
         dtype=np.float64, copy=True)

   # Subzone index mapping
   subs_obj = dggrs.getSubZones(zone, depth)
   subs_count = subs_obj.count
   subs_ptr = ffi.cast("uint64_t *", subs_obj.array)
   idx_map = { int(subs_ptr[i]): i for i in range(subs_count) }
   Instance.delete(subs_obj)

   # Extent and pixel row bounds
   ext = GeoExtent()
   dggrs.getZoneWGS84Extent(zone, ext)
   ll_lon = float(ext.ll.lon); ll_lat = float(ext.ll.lat)
   ur_lon = float(ext.ur.lon); ur_lat = float(ext.ur.lat)

   lon_ranges = _lon_ranges_for_extent(ll_lon, ur_lon)

   min_y = max(0, int(math.floor((origin_lat - ur_lat) / deg_per_pixel)))
   max_y = min(height - 1, int(math.ceil((origin_lat - ll_lat) / deg_per_pixel)) - 1)

   return values_map, subs_ptr, idx_map, lon_ranges, min_y, max_y, decode_s

def _initialize_dggal_worker():
   app = Application(appGlobals=globals());
   pydggal_setup(app)

# paint worker: maps shared memory and writes values
def _paint_worker(shm_zone_name: str, shm_out_name: str,
   width: int, height: int,
   deg_per_pixel: float,
   lon_ranges: List[Tuple[float,float]],
   min_y: int, max_y: int,
   subs_array: np.ndarray, values: np.ndarray,
   nodata: float, null_zone_int: int,
   idx_map: Dict[int,int],
   band_index: int, n_fields: int,
   origin_lon: float = -180.0):

   shm_zone = _shm.SharedMemory(name=shm_zone_name)
   zone_grid = np.ndarray((height, width), dtype=np.uint64, buffer=shm_zone.buf)

   shm_out = _shm.SharedMemory(name=shm_out_name)
   out_all = np.ndarray((n_fields, height, width), dtype=np.float32, buffer=shm_out.buf)
   out_band = out_all[band_index]

   nz = int(null_zone_int)
   nod = nodata

   for lon_min, lon_max in lon_ranges:
      if origin_lon > 0.0 and lon_max <= 0.0:
         lon_min += 360.0
         lon_max += 360.0
      min_x = max(0, int(math.floor((lon_min - origin_lon) / deg_per_pixel)))
      max_x = min(width - 1, int(math.ceil((lon_max - origin_lon) / deg_per_pixel)) - 1)
      if max_x < min_x:
         continue

      cols = max_x - min_x + 1

      block = zone_grid[min_y:max_y+1, min_x:max_x+1].astype(np.uint64, copy=False)
      block_flat = block.ravel()

      valid_mask = (block_flat != nz)
      if not np.any(valid_mask):
         continue

      valid_positions = np.flatnonzero(valid_mask)
      zone_vals = block_flat[valid_positions]

      idxs = np.fromiter((idx_map.get(int(z), -1) for z in zone_vals),
                         dtype=np.int32, count=zone_vals.size)

      present_mask = (idxs >= 0)
      if not np.any(present_mask):
         continue

      present_positions = valid_positions[present_mask]
      value_indices = idxs[present_mask]

      gathered_vals = values[value_indices]
      valid_value_mask = (gathered_vals != nod)
      if not np.any(valid_value_mask):
         continue

      final_positions = present_positions[valid_value_mask]
      final_values = gathered_vals[valid_value_mask].astype(np.float32, copy=False)

      rows_idx = final_positions // cols
      cols_idx = final_positions % cols
      out_band[min_y + rows_idx, min_x + cols_idx] = final_values

   shm_zone.close()
   shm_out.close()
   return None

# per-package worker: reconstruct store and DGGRSZone from ids inside worker
def _paint_package_worker(pkg_path: str,
   base_zone_id: int,
   base_ancestors_ids: List[int],
   worker_config: dict,
   root_level: int,
   depth: int,
   deg_per_pixel: float,
   width: int,
   height: int,
   shm_zone_name: str,
   shm_out_name: str,
   nodata: float,
   null_zone_int: int,
   fields: List[str],
   n_fields: int,
   origin_lon: float = -180.0, origin_lat: float = 90.0):

   data_root = worker_config["_data_root"]
   collection = worker_config["collection"]
   collection_config = worker_config["collection_config"]

   store = DGGSDataStore(data_root, collection, config=collection_config)
   dggrs = store.dggrs

   base_zone = DGGRSZone(base_zone_id)

   for root_zone in store.iter_roots_for_base(base_zone, root_level, up_to=False):
      values_map, subs_array, idx_map, lon_ranges, min_y, max_y, _decode_s = prepare_root(
         store, dggrs, pkg_path, root_zone, depth, deg_per_pixel, width, height, nodata, fields, origin_lat
      )
      if values_map is None: continue

      for band_index, field in enumerate(fields):
         values = values_map.get(field)
         if values is None or values.size == 0:
            continue
         _paint_worker(shm_zone_name, shm_out_name,
            width, height,
            deg_per_pixel,
            lon_ranges,
            min_y, max_y,
            subs_array, values,
            nodata, null_zone_int,
            idx_map,
            band_index, n_fields,
            origin_lon)

# top-level rasterize: streaming, no materialization of all roots
def rasterize_to_geotiff(store: DGGSDataStore, level: int, outfile: str, workers: int = 8,
   nodata: float = np.finfo(np.float32).max, compress: str = "lzw",
   debug: bool = False, max_packages: int = 0, fields: Optional[List[str]] = None,
   bbox: Optional[Tuple[float, float, float, float]] = None,
   wrap_antimeridian: bool = False) -> dict:

   start = time.time()
   logger.info("rasterize start level=%d workers=%d", level, workers)

   dggrs = store.dggrs
   depth = store.depth
   root_level = max(0, level - depth)
   target_depth = level - root_level

   extent = compute_store_extent(store, root_level, bbox=bbox, wrap_antimeridian=wrap_antimeridian)
   origin_lon, origin_lat = extent[1], extent[2]
   meters_per_subzone, deg_per_pixel, width, height, transform = compute_raster_dimensions(dggrs, level, extent)

   # determine which fields to include in output
   out_fields = list(fields) if fields is not None else store.fields
   n_fields = len(out_fields)

   MAX_ALLOC_BYTES = 7 * 1024**3

   itemsize = np.dtype(np.float32).itemsize
   size_out = n_fields * width * height * itemsize

   if size_out > MAX_ALLOC_BYTES:
      print(f"Output raster is {size_out:,} bytes; cap is {MAX_ALLOC_BYTES:,} bytes", flush=True)
      return {"elapsed_seconds": 0}

   logger.info("Allocating shared global zone_grid %dx%d (uint64) and out buffer (float32)", width, height)
   zone_grid, shm_zone = create_shared_zone_grid(width, height, int(nullZone))

   logger.info("Allocating float32 buffer %dx%d for %d fields", width, height, n_fields)
   shm_out = _shm.SharedMemory(create=True, size=size_out)
   out_shared = np.ndarray((n_fields, height, width), dtype=np.float32, buffer=shm_out.buf)
   out_shared.fill(nodata)

   # prefill zone grid in parent
   prefill_zone_grid(
      shm_zone.name, dggrs, level, deg_per_pixel, workers=workers,
      width=width, height=height, origin_lon=origin_lon, origin_lat=origin_lat
   )

   logger.info("zone grid fill complete")

   root_level = max(0, level - depth)

   # worker_config contains parsed collection.json to avoid disk reparse
   worker_config = {
      "_data_root": store.data_root,
      "collection": store.collection,
      "collection_config": store.config
   }

   futures = []
   submitted = 0
   null_zone_int = int(nullZone)

   with ProcessPoolExecutor(max_workers=workers, initializer=_initialize_dggal_worker) as ex:
      for pkg_path, base_zone_id, base_ancestors_ids in iter_packages(store, root_level):
         if max_packages and submitted >= max_packages:
            break
         submitted += 1
         fut = ex.submit(
            _paint_package_worker,
            pkg_path, base_zone_id, base_ancestors_ids,
            worker_config, root_level, target_depth,
            deg_per_pixel, width, height,
            shm_zone.name, shm_out.name,
            float(nodata), null_zone_int,
            out_fields, n_fields,
            origin_lon, origin_lat
         )
         futures.append(fut)

      for fut in as_completed(futures):
         fut.result()

   elapsed = time.time() - start
   logger.info("rasterize complete elapsed=%.2f s", elapsed)

   profile = {
      "driver": "GTiff",
      "height": height,
      "width": width,
      "count": n_fields,
      "dtype": "float32",
      "crs": "EPSG:4326",
      "transform": transform,
      "nodata": nodata,
      "compress": compress
   }

   os.makedirs(os.path.dirname(outfile) or ".", exist_ok=True)
   with rasterio.open(outfile, "w", **profile) as dst:
      dst.write(out_shared)

   # cleanup shared memory handles
   shm_out.close()
   shm_out.unlink()
   shm_zone.close()
   shm_zone.unlink()

   return {"elapsed_seconds": elapsed}
