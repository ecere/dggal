//////////////////////////////////////////////////////////////////////////////// ////////////////////////
//////////////////////////////////////////////////////////////////////////////// ////////////////////////
////                                                                        //// ////////////////////////
////    dggsStore Module                                                    //// ////////////////////////
////                                                                        //// ////////////////////////
//////////////////////////////////////////////////////////////////////////////// ////////////////////////
//////////////////////////////////////////////////////////////////////////////// ////////////////////////


#if !defined(__DGGSSTORE_H__)
#define __DGGSSTORE_H__

// #define CPP11 (defined(__cplusplus) && __cplusplus >= 201103L)

#ifdef __cplusplus

extern "C" {

#endif

////////////////////////////////////////////////////////////// includes //////// ////////////////
//////////////////////////////////////////////////////////////////////////////// ////////////////
//////////////////////////////////////////////////////////////////////////////// ////////////////

#include "ecrt.h"
#include "ecrt.h"
// #include "eCSQLite.h"
typedef C(Instance) C(SQLiteDB);
#include "dggal.h"


#if !defined(DGGSSTORE_MODULE_NAME)
#define DGGSSTORE_MODULE_NAME "dggsStore"
#endif

#undef THIS_LIB_IMPORT
#ifdef DGGSSTORE_EXPORT
#define THIS_LIB_IMPORT LIB_EXPORT
#elif defined(BINDINGS_SHARED)
#define THIS_LIB_IMPORT LIB_IMPORT
#else
#define THIS_LIB_IMPORT
#endif



// namespace /////////////// //////////////////////////////////////////////////////////////////// ////////////////////////////////
// namespace /////////////// ////////    //////////////////////////////////////////////////////// ////////////////////////////////
// namespace /////////////// //////////////////////////////////////////////////////////////////// ////////////////////////////////


// start -- moved backwards outputs
typedef C(Instance) C(DGGSStoreConfig);
struct CM(DGGSDataStore)
{
   C(String) dataRoot;
   C(String) collection;
   char collectionDir[MAX_LOCATION];
   C(DGGSStoreConfig) config;
   C(DGGRS) dggrs;
   int depth;
   int maxRefinementLevel;
   C(Array) fields;
   C(bool) isVector;
   int groupSize;
   int deepestRoot;
   int group0Size;
   C(Mutex) * writeMutex;
};
typedef C(Instance) C(DGGSDataStore);
typedef C(SQLiteDB) C(PackageDB);
// end -- moved backwards outputs
typedef struct C(BaseZoneEntry) C(BaseZoneEntry);
typedef C(Array) T(Array, DGGRSZone);
typedef C(Array) T(Array, String);
typedef C(Array) T(Array, BaseZoneEntry);
struct C(BaseZoneEntry)
{
   C(DGGRSZone) baseZone;
   C(Array) baseAncestors;
};
extern THIS_LIB_IMPORT int (* DGGSDataStore__base_level_for_root)(C(DGGSDataStore) __this, int root_level);

extern THIS_LIB_IMPORT void (* DGGSDataStore__collectBasesUnderLvl0)(C(DGGSDataStore) __this, C(DGGRSZone) lvl0, int baseLevel, C(bool) upTo, const C(GeoExtent) * bbox, C(Array) out);

extern THIS_LIB_IMPORT C(Array) (* DGGSDataStore__compute_ancestral_group_base_list)(C(DGGSDataStore) __this, C(DGGRSZone) zone);

extern THIS_LIB_IMPORT void (* DGGSDataStore__compute_fields)(C(DGGSDataStore) __this);

extern THIS_LIB_IMPORT void (* DGGSDataStore__compute_groups)(C(DGGSDataStore) __this);

extern THIS_LIB_IMPORT C(bool) (* DGGSDataStore__is_base_level)(C(DGGSDataStore) __this, int level);

extern THIS_LIB_IMPORT C(bool) (* DGGSDataStore__zoneIntersectsExtent)(C(DGGSDataStore) __this, C(DGGRS) dggrs, C(DGGRSZone) zone, const C(GeoExtent) * bbox);

extern THIS_LIB_IMPORT void (* DGGSDataStore_aggregateOverviews)(C(DGGSDataStore) __this);

extern THIS_LIB_IMPORT C(FieldValue) (* DGGSDataStore_buildDGGSJSONFromValues)(C(DGGSDataStore) __this, C(DGGRSZone) zone, C(Map) collectedValues);

extern THIS_LIB_IMPORT C(String) (* DGGSDataStore_compute_package_path_for_root_zone)(C(DGGSDataStore) __this, C(DGGRSZone) zone, C(Array) base_ancestor_list);

extern THIS_LIB_IMPORT C(bool) (* DGGSDataStore_findFirstSqlite)(C(DGGSDataStore) __this, constString dirPath, char * outPath);

extern THIS_LIB_IMPORT int (* DGGSDataStore_getZonePrimaryChildren)(C(DGGSDataStore) __this, C(DGGRSZone) zone, C(DGGRSZone) * children);

extern THIS_LIB_IMPORT C(DGGSDataStore) (* DGGSDataStore_init)(constString data_root, constString collection_name, C(DGGSStoreConfig) cfg);

extern THIS_LIB_IMPORT C(Array) (* DGGSDataStore_listBases)(C(DGGSDataStore) __this, int rootLevel, C(bool) upTo, const C(GeoExtent) * bbox);

extern THIS_LIB_IMPORT C(Array) (* DGGSDataStore_listRootsForBase)(C(DGGSDataStore) __this, C(DGGRSZone) baseZone, int level, C(bool) upTo, const C(GeoExtent) * bbox);

extern THIS_LIB_IMPORT C(PackageDB) (* DGGSDataStore_openPackage)(C(DGGSDataStore) __this, constString pkg_path, C(bool) forWrite);

extern THIS_LIB_IMPORT C(bool) (* DGGSDataStore_read_and_decode_zone_blob)(C(DGGSDataStore) __this, constString pkg_path, C(DGGRSZone) zone, C(FieldValue) * decoded);

extern THIS_LIB_IMPORT C(bool) (* DGGSDataStore_writeAndEncodeZoneBlob)(C(DGGSDataStore) __this, constString pkgPath, C(DGGRSZone) zone, const C(FieldValue) * value, C(bool) compress);

extern THIS_LIB_IMPORT C(bool) (* DGGSDataStore_writeCollectionConfig)(C(DGGSDataStore) __this);

extern THIS_LIB_IMPORT void (* DGGSDataStore_writeZoneBatch)(C(DGGSDataStore) __this, C(DGGRSZone) baseZone, C(Map) entries, C(Array) baseAncestorList, constString pkgPath, C(bool) precompressed);

extern THIS_LIB_IMPORT C(bool) (* DGGSDataStore_writeZoneBlob)(C(DGGSDataStore) __this, constString pkgPath, C(DGGRSZone) zone, const byte * data, uint size);

extern THIS_LIB_IMPORT C(bool) (* DGGSDataStore_zone_data_exists)(C(DGGSDataStore) __this, constString pkg_path, C(DGGRSZone) zone);

struct CM(DGGSStoreConfig)
{
   C(String) dggrs;
   int depth;
   int maxRefinementLevel;
   int groupSize;
   C(String) title;
   C(String) description;
   C(String) version;
};
extern THIS_LIB_IMPORT C(PackageDB) (* PackageDB_openPackage)(constString path, C(bool) forWrite);

extern THIS_LIB_IMPORT C(bool) (* PackageDB_readAndDecodeZoneBlob)(C(PackageDB) __this, C(DGGRS) dggrs, C(DGGRSZone) zone, C(FieldValue) * decoded);

extern THIS_LIB_IMPORT C(bool) (* PackageDB_readZoneValues)(C(PackageDB) __this, C(DGGRS) dggrs, C(DGGRSZone) zone, C(Array) rawBuf, int depth_idx, int num_fields, const char ** field_names, C(Array) * out_arrays, C(Array) * out_validities, C(bool) * out_present);

extern THIS_LIB_IMPORT C(bool) (* PackageDB_zoneExists)(C(PackageDB) __this, C(DGGRS) dggrs, C(DGGRSZone) zone);

extern THIS_LIB_IMPORT C(FieldValue) (FDCL(makeDGGSJSONBlob))(constString dggrsUri, constString zoneText, C(Map) fieldsMap);
extern THIS_LIB_IMPORT C(FieldValue) (FDCL(makeDGGSJSONDepth))(int d, int countCentroids, C(Array) sampledValues);
extern THIS_LIB_IMPORT C(Array) (FDCL(read_package_root_ids_from_sqlite))(const char * pkg_path_cstr, int limit);
extern THIS_LIB_IMPORT C(Array) (FDCL(toBlob))(const C(FieldValue) * obj, C(bool) compress);
extern THIS_LIB_IMPORT C(bool) (FDCL(ubjson_decode))(C(FieldValue) * contents, const byte * data, uint64 len);
extern THIS_LIB_IMPORT C(bool) (FDCL(ubjson_encode))(const C(FieldValue) * fv, C(Array) out, C(bool) use_typed_containers, C(bool) use_counted_containers);

extern THIS_LIB_IMPORT C(Class) * CO(BaseZoneEntry);
extern THIS_LIB_IMPORT C(Class) * CO(DGGSDataStore);
extern THIS_LIB_IMPORT C(Class) * CO(DGGSStoreConfig);
extern THIS_LIB_IMPORT C(Class) * CO(PackageDB);

extern THIS_LIB_IMPORT C(Module) dggsStore_init(C(Module) fromModule);



#ifdef __cplusplus

};

#endif

#endif // !defined(__DGGSSTORE_H__)
