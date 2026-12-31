#include "dggsStore.h"

// Global Functions Objects

LIB_EXPORT C(GlobalFunction) * FUNCTION(makeDGGSJSONBlob);
LIB_EXPORT C(GlobalFunction) * FUNCTION(makeDGGSJSONDepth);
LIB_EXPORT C(GlobalFunction) * FUNCTION(read_package_root_ids_from_sqlite);
LIB_EXPORT C(GlobalFunction) * FUNCTION(toBlob);
LIB_EXPORT C(GlobalFunction) * FUNCTION(ubjson_decode);
LIB_EXPORT C(GlobalFunction) * FUNCTION(ubjson_encode);



// Virtual Methods

LIB_EXPORT C(Method) * METHOD(DGGSDataStore, _base_level_for_root);
LIB_EXPORT C(Method) * METHOD(DGGSDataStore, _collectBasesUnderLvl0);
LIB_EXPORT C(Method) * METHOD(DGGSDataStore, _compute_ancestral_group_base_list);
LIB_EXPORT C(Method) * METHOD(DGGSDataStore, _compute_fields);
LIB_EXPORT C(Method) * METHOD(DGGSDataStore, _compute_groups);
LIB_EXPORT C(Method) * METHOD(DGGSDataStore, _is_base_level);
LIB_EXPORT C(Method) * METHOD(DGGSDataStore, _zoneIntersectsExtent);
LIB_EXPORT C(Method) * METHOD(DGGSDataStore, aggregateOverviews);
LIB_EXPORT C(Method) * METHOD(DGGSDataStore, buildDGGSJSONFromValues);
LIB_EXPORT C(Method) * METHOD(DGGSDataStore, compute_package_path_for_root_zone);
LIB_EXPORT C(Method) * METHOD(DGGSDataStore, findFirstSqlite);
LIB_EXPORT C(Method) * METHOD(DGGSDataStore, getZonePrimaryChildren);
LIB_EXPORT C(Method) * METHOD(DGGSDataStore, init);
LIB_EXPORT C(Method) * METHOD(DGGSDataStore, listBases);
LIB_EXPORT C(Method) * METHOD(DGGSDataStore, listRootsForBase);
LIB_EXPORT C(Method) * METHOD(DGGSDataStore, openPackage);
LIB_EXPORT C(Method) * METHOD(DGGSDataStore, read_and_decode_zone_blob);
LIB_EXPORT C(Method) * METHOD(DGGSDataStore, writeAndEncodeZoneBlob);
LIB_EXPORT C(Method) * METHOD(DGGSDataStore, writeCollectionConfig);
LIB_EXPORT C(Method) * METHOD(DGGSDataStore, writeZoneBatch);
LIB_EXPORT C(Method) * METHOD(DGGSDataStore, writeZoneBlob);
LIB_EXPORT C(Method) * METHOD(DGGSDataStore, zone_data_exists);

LIB_EXPORT C(Method) * METHOD(PackageDB, openPackage);
LIB_EXPORT C(Method) * METHOD(PackageDB, readAndDecodeZoneBlob);
LIB_EXPORT C(Method) * METHOD(PackageDB, readZoneValues);
LIB_EXPORT C(Method) * METHOD(PackageDB, zoneExists);




// Methods Function Pointers

LIB_EXPORT int (* DGGSDataStore__base_level_for_root)(C(DGGSDataStore) __this, int root_level);
LIB_EXPORT void (* DGGSDataStore__collectBasesUnderLvl0)(C(DGGSDataStore) __this, C(DGGRSZone) lvl0, int baseLevel, C(bool) upTo, const C(GeoExtent) * bbox, C(Array) out);
LIB_EXPORT C(Array) (* DGGSDataStore__compute_ancestral_group_base_list)(C(DGGSDataStore) __this, C(DGGRSZone) zone);
LIB_EXPORT void (* DGGSDataStore__compute_fields)(C(DGGSDataStore) __this);
LIB_EXPORT void (* DGGSDataStore__compute_groups)(C(DGGSDataStore) __this);
LIB_EXPORT C(bool) (* DGGSDataStore__is_base_level)(C(DGGSDataStore) __this, int level);
LIB_EXPORT C(bool) (* DGGSDataStore__zoneIntersectsExtent)(C(DGGSDataStore) __this, C(DGGRS) dggrs, C(DGGRSZone) zone, const C(GeoExtent) * bbox);
LIB_EXPORT void (* DGGSDataStore_aggregateOverviews)(C(DGGSDataStore) __this);
LIB_EXPORT C(FieldValue) (* DGGSDataStore_buildDGGSJSONFromValues)(C(DGGSDataStore) __this, C(DGGRSZone) zone, C(Map) collectedValues);
LIB_EXPORT C(String) (* DGGSDataStore_compute_package_path_for_root_zone)(C(DGGSDataStore) __this, C(DGGRSZone) zone, C(Array) base_ancestor_list);
LIB_EXPORT C(bool) (* DGGSDataStore_findFirstSqlite)(C(DGGSDataStore) __this, constString dirPath, char * outPath);
LIB_EXPORT int (* DGGSDataStore_getZonePrimaryChildren)(C(DGGSDataStore) __this, C(DGGRSZone) zone, C(DGGRSZone) * children);
LIB_EXPORT C(DGGSDataStore) (* DGGSDataStore_init)(constString data_root, constString collection_name, C(DGGSStoreConfig) cfg);
LIB_EXPORT C(Array) (* DGGSDataStore_listBases)(C(DGGSDataStore) __this, int rootLevel, C(bool) upTo, const C(GeoExtent) * bbox);
LIB_EXPORT C(Array) (* DGGSDataStore_listRootsForBase)(C(DGGSDataStore) __this, C(DGGRSZone) baseZone, int level, C(bool) upTo, const C(GeoExtent) * bbox);
LIB_EXPORT C(PackageDB) (* DGGSDataStore_openPackage)(C(DGGSDataStore) __this, constString pkg_path, C(bool) forWrite);
LIB_EXPORT C(bool) (* DGGSDataStore_read_and_decode_zone_blob)(C(DGGSDataStore) __this, constString pkg_path, C(DGGRSZone) zone, C(FieldValue) * decoded);
LIB_EXPORT C(bool) (* DGGSDataStore_writeAndEncodeZoneBlob)(C(DGGSDataStore) __this, constString pkgPath, C(DGGRSZone) zone, const C(FieldValue) * value, C(bool) compress);
LIB_EXPORT C(bool) (* DGGSDataStore_writeCollectionConfig)(C(DGGSDataStore) __this);
LIB_EXPORT void (* DGGSDataStore_writeZoneBatch)(C(DGGSDataStore) __this, C(DGGRSZone) baseZone, C(Map) entries, C(Array) baseAncestorList, constString pkgPath, C(bool) precompressed);
LIB_EXPORT C(bool) (* DGGSDataStore_writeZoneBlob)(C(DGGSDataStore) __this, constString pkgPath, C(DGGRSZone) zone, const byte * data, uint size);
LIB_EXPORT C(bool) (* DGGSDataStore_zone_data_exists)(C(DGGSDataStore) __this, constString pkg_path, C(DGGRSZone) zone);

LIB_EXPORT C(PackageDB) (* PackageDB_openPackage)(constString path, C(bool) forWrite);
LIB_EXPORT C(bool) (* PackageDB_readAndDecodeZoneBlob)(C(PackageDB) __this, C(DGGRS) dggrs, C(DGGRSZone) zone, C(FieldValue) * decoded);
LIB_EXPORT C(bool) (* PackageDB_readZoneValues)(C(PackageDB) __this, C(DGGRS) dggrs, C(DGGRSZone) zone, C(Array) rawBuf, int depth_idx, int num_fields, const char ** field_names, C(Array) * out_arrays, C(Array) * out_validities, C(bool) * out_present);
LIB_EXPORT C(bool) (* PackageDB_zoneExists)(C(PackageDB) __this, C(DGGRS) dggrs, C(DGGRSZone) zone);




// Properties




// Classes

// bitClass
// enumClass
// unitClass
// systemClass
// structClass
LIB_EXPORT C(Class) * CO(BaseZoneEntry);
// noHeadClass
// normalClass
LIB_EXPORT C(Class) * CO(DGGSDataStore);
LIB_EXPORT C(Class) * CO(DGGSStoreConfig);
LIB_EXPORT C(Class) * CO(PackageDB);



// Virtual Method IDs




// Global Functions

LIB_EXPORT C(FieldValue) (* FPTR(makeDGGSJSONBlob))(constString dggrsUri, constString zoneText, C(Map) fieldsMap);
LIB_EXPORT C(FieldValue) (* FPTR(makeDGGSJSONDepth))(int d, int countCentroids, C(Array) sampledValues);
LIB_EXPORT C(Array) (* FPTR(read_package_root_ids_from_sqlite))(const char * pkg_path_cstr, int limit);
LIB_EXPORT C(Array) (* FPTR(toBlob))(const C(FieldValue) * obj, C(bool) compress);
LIB_EXPORT C(bool) (* FPTR(ubjson_decode))(C(FieldValue) * contents, const byte * data, uint64 len);
LIB_EXPORT C(bool) (* FPTR(ubjson_encode))(const C(FieldValue) * fv, C(Array) out, C(bool) use_typed_containers, C(bool) use_counted_containers);

#ifdef EC_STATIC
unsigned int __eCDll_Load_dggsStore(C(Module) * module);
unsigned int __eCDll_Unload_dggsStore(C(Module) * module);
#endif

LIB_EXPORT C(Module) dggsStore_init(C(Module) fromModule)
{
#ifdef EC_STATIC
   C(Module) module = Module_loadStatic(fromModule, DGGSSTORE_MODULE_NAME, true, (void *)(__eCDll_Load_dggsStore), (void *)(__eCDll_Unload_dggsStore));
#else
   C(Module) module = Module_load(fromModule, DGGSSTORE_MODULE_NAME, AccessMode_publicAccess);
#endif

#ifdef _DEBUG
   // printf("%s_init\n", "dggsStore");
#endif

   if(module)
   {
      // Set up all the CO(x) *, property, method, ...


      CO(BaseZoneEntry) = eC_findClass(module, "BaseZoneEntry");
      CO(DGGSDataStore) = eC_findClass(module, "DGGSDataStore");
      if(CO(DGGSDataStore))
      {
         METHOD(DGGSDataStore, _base_level_for_root) = Class_findMethod(CO(DGGSDataStore), "_base_level_for_root", module);
         if(METHOD(DGGSDataStore, _base_level_for_root))
            DGGSDataStore__base_level_for_root = (int (*)(C(DGGSDataStore), int))METHOD(DGGSDataStore, _base_level_for_root)->function;

         METHOD(DGGSDataStore, _collectBasesUnderLvl0) = Class_findMethod(CO(DGGSDataStore), "_collectBasesUnderLvl0", module);
         if(METHOD(DGGSDataStore, _collectBasesUnderLvl0))
            DGGSDataStore__collectBasesUnderLvl0 = (void (*)(C(DGGSDataStore), C(DGGRSZone), int, C(bool), const C(GeoExtent) *, C(Array)))METHOD(DGGSDataStore, _collectBasesUnderLvl0)->function;

         METHOD(DGGSDataStore, _compute_ancestral_group_base_list) = Class_findMethod(CO(DGGSDataStore), "_compute_ancestral_group_base_list", module);
         if(METHOD(DGGSDataStore, _compute_ancestral_group_base_list))
            DGGSDataStore__compute_ancestral_group_base_list = (C(Array) (*)(C(DGGSDataStore), C(DGGRSZone)))METHOD(DGGSDataStore, _compute_ancestral_group_base_list)->function;

         METHOD(DGGSDataStore, _compute_fields) = Class_findMethod(CO(DGGSDataStore), "_compute_fields", module);
         if(METHOD(DGGSDataStore, _compute_fields))
            DGGSDataStore__compute_fields = (void (*)(C(DGGSDataStore)))METHOD(DGGSDataStore, _compute_fields)->function;

         METHOD(DGGSDataStore, _compute_groups) = Class_findMethod(CO(DGGSDataStore), "_compute_groups", module);
         if(METHOD(DGGSDataStore, _compute_groups))
            DGGSDataStore__compute_groups = (void (*)(C(DGGSDataStore)))METHOD(DGGSDataStore, _compute_groups)->function;

         METHOD(DGGSDataStore, _is_base_level) = Class_findMethod(CO(DGGSDataStore), "_is_base_level", module);
         if(METHOD(DGGSDataStore, _is_base_level))
            DGGSDataStore__is_base_level = (C(bool) (*)(C(DGGSDataStore), int))METHOD(DGGSDataStore, _is_base_level)->function;

         METHOD(DGGSDataStore, _zoneIntersectsExtent) = Class_findMethod(CO(DGGSDataStore), "_zoneIntersectsExtent", module);
         if(METHOD(DGGSDataStore, _zoneIntersectsExtent))
            DGGSDataStore__zoneIntersectsExtent = (C(bool) (*)(C(DGGSDataStore), C(DGGRS), C(DGGRSZone), const C(GeoExtent) *))METHOD(DGGSDataStore, _zoneIntersectsExtent)->function;

         METHOD(DGGSDataStore, aggregateOverviews) = Class_findMethod(CO(DGGSDataStore), "aggregateOverviews", module);
         if(METHOD(DGGSDataStore, aggregateOverviews))
            DGGSDataStore_aggregateOverviews = (void (*)(C(DGGSDataStore)))METHOD(DGGSDataStore, aggregateOverviews)->function;

         METHOD(DGGSDataStore, buildDGGSJSONFromValues) = Class_findMethod(CO(DGGSDataStore), "buildDGGSJSONFromValues", module);
         if(METHOD(DGGSDataStore, buildDGGSJSONFromValues))
            DGGSDataStore_buildDGGSJSONFromValues = (C(FieldValue) (*)(C(DGGSDataStore), C(DGGRSZone), C(Map)))METHOD(DGGSDataStore, buildDGGSJSONFromValues)->function;

         METHOD(DGGSDataStore, compute_package_path_for_root_zone) = Class_findMethod(CO(DGGSDataStore), "compute_package_path_for_root_zone", module);
         if(METHOD(DGGSDataStore, compute_package_path_for_root_zone))
            DGGSDataStore_compute_package_path_for_root_zone = (C(String) (*)(C(DGGSDataStore), C(DGGRSZone), C(Array)))METHOD(DGGSDataStore, compute_package_path_for_root_zone)->function;

         METHOD(DGGSDataStore, findFirstSqlite) = Class_findMethod(CO(DGGSDataStore), "findFirstSqlite", module);
         if(METHOD(DGGSDataStore, findFirstSqlite))
            DGGSDataStore_findFirstSqlite = (C(bool) (*)(C(DGGSDataStore), constString, char *))METHOD(DGGSDataStore, findFirstSqlite)->function;

         METHOD(DGGSDataStore, getZonePrimaryChildren) = Class_findMethod(CO(DGGSDataStore), "getZonePrimaryChildren", module);
         if(METHOD(DGGSDataStore, getZonePrimaryChildren))
            DGGSDataStore_getZonePrimaryChildren = (int (*)(C(DGGSDataStore), C(DGGRSZone), C(DGGRSZone) *))METHOD(DGGSDataStore, getZonePrimaryChildren)->function;

         METHOD(DGGSDataStore, init) = Class_findMethod(CO(DGGSDataStore), "init", module);
         if(METHOD(DGGSDataStore, init))
            DGGSDataStore_init = (C(DGGSDataStore) (*)(constString, constString, C(DGGSStoreConfig)))METHOD(DGGSDataStore, init)->function;

         METHOD(DGGSDataStore, listBases) = Class_findMethod(CO(DGGSDataStore), "listBases", module);
         if(METHOD(DGGSDataStore, listBases))
            DGGSDataStore_listBases = (C(Array) (*)(C(DGGSDataStore), int, C(bool), const C(GeoExtent) *))METHOD(DGGSDataStore, listBases)->function;

         METHOD(DGGSDataStore, listRootsForBase) = Class_findMethod(CO(DGGSDataStore), "listRootsForBase", module);
         if(METHOD(DGGSDataStore, listRootsForBase))
            DGGSDataStore_listRootsForBase = (C(Array) (*)(C(DGGSDataStore), C(DGGRSZone), int, C(bool), const C(GeoExtent) *))METHOD(DGGSDataStore, listRootsForBase)->function;

         METHOD(DGGSDataStore, openPackage) = Class_findMethod(CO(DGGSDataStore), "openPackage", module);
         if(METHOD(DGGSDataStore, openPackage))
            DGGSDataStore_openPackage = (C(PackageDB) (*)(C(DGGSDataStore), constString, C(bool)))METHOD(DGGSDataStore, openPackage)->function;

         METHOD(DGGSDataStore, read_and_decode_zone_blob) = Class_findMethod(CO(DGGSDataStore), "read_and_decode_zone_blob", module);
         if(METHOD(DGGSDataStore, read_and_decode_zone_blob))
            DGGSDataStore_read_and_decode_zone_blob = (C(bool) (*)(C(DGGSDataStore), constString, C(DGGRSZone), C(FieldValue) *))METHOD(DGGSDataStore, read_and_decode_zone_blob)->function;

         METHOD(DGGSDataStore, writeAndEncodeZoneBlob) = Class_findMethod(CO(DGGSDataStore), "writeAndEncodeZoneBlob", module);
         if(METHOD(DGGSDataStore, writeAndEncodeZoneBlob))
            DGGSDataStore_writeAndEncodeZoneBlob = (C(bool) (*)(C(DGGSDataStore), constString, C(DGGRSZone), const C(FieldValue) *, C(bool)))METHOD(DGGSDataStore, writeAndEncodeZoneBlob)->function;

         METHOD(DGGSDataStore, writeCollectionConfig) = Class_findMethod(CO(DGGSDataStore), "writeCollectionConfig", module);
         if(METHOD(DGGSDataStore, writeCollectionConfig))
            DGGSDataStore_writeCollectionConfig = (C(bool) (*)(C(DGGSDataStore)))METHOD(DGGSDataStore, writeCollectionConfig)->function;

         METHOD(DGGSDataStore, writeZoneBatch) = Class_findMethod(CO(DGGSDataStore), "writeZoneBatch", module);
         if(METHOD(DGGSDataStore, writeZoneBatch))
            DGGSDataStore_writeZoneBatch = (void (*)(C(DGGSDataStore), C(DGGRSZone), C(Map), C(Array), constString, C(bool)))METHOD(DGGSDataStore, writeZoneBatch)->function;

         METHOD(DGGSDataStore, writeZoneBlob) = Class_findMethod(CO(DGGSDataStore), "writeZoneBlob", module);
         if(METHOD(DGGSDataStore, writeZoneBlob))
            DGGSDataStore_writeZoneBlob = (C(bool) (*)(C(DGGSDataStore), constString, C(DGGRSZone), const byte *, uint))METHOD(DGGSDataStore, writeZoneBlob)->function;

         METHOD(DGGSDataStore, zone_data_exists) = Class_findMethod(CO(DGGSDataStore), "zone_data_exists", module);
         if(METHOD(DGGSDataStore, zone_data_exists))
            DGGSDataStore_zone_data_exists = (C(bool) (*)(C(DGGSDataStore), constString, C(DGGRSZone)))METHOD(DGGSDataStore, zone_data_exists)->function;
      }
      CO(DGGSStoreConfig) = eC_findClass(module, "DGGSStoreConfig");
      CO(PackageDB) = eC_findClass(module, "PackageDB");
      if(CO(PackageDB))
      {
         METHOD(PackageDB, openPackage) = Class_findMethod(CO(PackageDB), "openPackage", module);
         if(METHOD(PackageDB, openPackage))
            PackageDB_openPackage = (C(PackageDB) (*)(constString, C(bool)))METHOD(PackageDB, openPackage)->function;

         METHOD(PackageDB, readAndDecodeZoneBlob) = Class_findMethod(CO(PackageDB), "readAndDecodeZoneBlob", module);
         if(METHOD(PackageDB, readAndDecodeZoneBlob))
            PackageDB_readAndDecodeZoneBlob = (C(bool) (*)(C(PackageDB), C(DGGRS), C(DGGRSZone), C(FieldValue) *))METHOD(PackageDB, readAndDecodeZoneBlob)->function;

         METHOD(PackageDB, readZoneValues) = Class_findMethod(CO(PackageDB), "readZoneValues", module);
         if(METHOD(PackageDB, readZoneValues))
            PackageDB_readZoneValues = (C(bool) (*)(C(PackageDB), C(DGGRS), C(DGGRSZone), C(Array), int, int, const char **, C(Array) *, C(Array) *, C(bool) *))METHOD(PackageDB, readZoneValues)->function;

         METHOD(PackageDB, zoneExists) = Class_findMethod(CO(PackageDB), "zoneExists", module);
         if(METHOD(PackageDB, zoneExists))
            PackageDB_zoneExists = (C(bool) (*)(C(PackageDB), C(DGGRS), C(DGGRSZone)))METHOD(PackageDB, zoneExists)->function;
      }



         // Set up all the function pointers, ...

      FUNCTION(makeDGGSJSONBlob) = eC_findFunction(module, "makeDGGSJSONBlob");
      if(FUNCTION(makeDGGSJSONBlob))
         FPTR(makeDGGSJSONBlob) = (void *)FUNCTION(makeDGGSJSONBlob)->function;

      FUNCTION(makeDGGSJSONDepth) = eC_findFunction(module, "makeDGGSJSONDepth");
      if(FUNCTION(makeDGGSJSONDepth))
         FPTR(makeDGGSJSONDepth) = (void *)FUNCTION(makeDGGSJSONDepth)->function;

      FUNCTION(read_package_root_ids_from_sqlite) = eC_findFunction(module, "read_package_root_ids_from_sqlite");
      if(FUNCTION(read_package_root_ids_from_sqlite))
         FPTR(read_package_root_ids_from_sqlite) = (void *)FUNCTION(read_package_root_ids_from_sqlite)->function;

      FUNCTION(toBlob) = eC_findFunction(module, "toBlob");
      if(FUNCTION(toBlob))
         FPTR(toBlob) = (void *)FUNCTION(toBlob)->function;

      FUNCTION(ubjson_decode) = eC_findFunction(module, "ubjson_decode");
      if(FUNCTION(ubjson_decode))
         FPTR(ubjson_decode) = (void *)FUNCTION(ubjson_decode)->function;

      FUNCTION(ubjson_encode) = eC_findFunction(module, "ubjson_encode");
      if(FUNCTION(ubjson_encode))
         FPTR(ubjson_encode) = (void *)FUNCTION(ubjson_encode)->function;

   }
   else
      printf("Unable to load eC module: %s\n", DGGSSTORE_MODULE_NAME);
   return module;
}
