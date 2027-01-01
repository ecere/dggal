#ifdef EC_STATIC
#define STATIC static
#else
#define STATIC
#endif

public import STATIC "ecrt"
public import STATIC "dggal"
public import STATIC "eCSQLite"
import "gunzip"
import "ubjson"

private:

#if defined(__WIN32__)
#define WIN32_LEAN_AND_MEAN
#define GetFreeSpace _GetFreeSpace
#define String String_
#define GetObject GetObject_
#define Size Size_

#include <windows.h>
#undef String
#undef GetFreeSpace
#undef GetObject
#undef Size
static int64 getNumCPUs()
{
   SYSTEM_INFO si;
   GetSystemInfo(&si);
   return si.dwNumberOfProcessors > 0 ? si.dwNumberOfProcessors : 1;
}
#else
#include <unistd.h>
static int64 getNumCPUs()
{
   int64 n = sysconf(_SC_NPROCESSORS_ONLN);
   return n > 0 ? n : 1;
}
#endif

public class DGGSStoreConfig
{
public:
   String dggrs;
   int depth;
   int maxRefinementLevel;
   int groupSize;
   String title, description, version;

   ~DGGSStoreConfig()
   {
      delete dggrs;
      delete title;
      delete description;
      delete version;
   }
}

public struct BaseZoneEntry
{
   DGGRSZone baseZone;
   Array<DGGRSZone> baseAncestors;
};

// ---------------- Blob helpers ----------------

// decompress_blob: returns new byte* buffer (caller must delete) and sets outLen
static byte * decompress_blob(const byte *blob, uint64 blobLen, uint64 *outLen)
{
   byte *result = null;
   uint64 rawLen = 0;
   bool isGzip = false;

   *outLen = 0;

   if(blob != null && blobLen > 0)
   {
      if(blobLen >= 2 && blob[0] == 0x1f && blob[1] == 0x8b)
         isGzip = true;

      if(isGzip)
      {
         rawLen = gunzip(blob, blobLen, &result);
         if(result != null && rawLen > 0)
            *outLen = rawLen;
         else
         {
            delete result;
            *outLen = 0;
         }
      }
      else
      {
         result = new byte[blobLen];
         memcpy(result, blob, blobLen);
         *outLen = blobLen;
      }
   }
   return result;
}

// decode_blob: decompress then UBJSON-decode; returns FieldValue (map/array/primitive)
static bool decode_blob(const byte *blob, uint64 blobLen, FieldValue decoded)
{
   bool result = false;

   if(blob != null && blobLen > 0)
   {
      uint64 rawLen = 0;
      byte *raw = decompress_blob(blob, blobLen, &rawLen);
      if(raw && rawLen > 0)
         result = ubjson_decode(decoded, raw, rawLen);
      delete raw;
   }
   return result;
}

static bool ensureDirs(const String dirPath)
{
   bool result = true;

   if(dirPath && dirPath[0] && !FileExists(dirPath).isDirectory)
   {
      char parent[MAX_LOCATION];
      if(StripLastDirectory(dirPath, parent))
         result = ensureDirs(parent);
      if(result)
         result = MakeDir(dirPath);
   }
   return result;
}

public Array<byte> toBlob(const FieldValue obj, bool compress)
{
   Array<byte> result = null;
   Array<byte> ub { minAllocSize = 65536 };
   if(ubjson_encode(obj, ub, true, true) && ub.count > 0)
   {
      if(compress)
      {
         byte * gz = null;
         uint64 gzSize = gzip(ub.array, ub.count, &gz);
         if(gz && gzSize > 0)
         {
            result = { size = (uint)gzSize };
            memcpy(result.array, gz, (size_t)gzSize);
            delete gz;
         }
         delete ub;
      }
      else
         result = ub;
   }
   else
      delete ub;
   return result;
}

static bool ubjson_extract_dggs_values(const byte *data, uint64 len, int target_depth,
   int num_fields, const char **field_names, Array<double> *out_arrays, Array<uint64> *out_validities, uint *out_present)
{
   bool result = false;
   int f;

   if(out_present) for(f = 0; f < num_fields; f++) out_present[f] = 0;
   if(out_arrays) for(f = 0; f < num_fields; f++) if(out_arrays[f]) out_arrays[f].size = 0;
   if(out_validities) for(f = 0; f < num_fields; f++) if(out_validities[f]) out_validities[f].size = 0;

   if(data && len > 0 && out_arrays && out_present)
   {
      uint64 pos = 0;
      UBJContainer root { };

      result = ubjson_open_container(data, len, &pos, root, (UBJMarker)0) && root.kind == UBJMarker::object;
      while(result && ubjson_next_element(data, len, &pos, root))
      {
         const char *kptr = null;
         int64 klen = 0;

         result = ubjson_read_key(data, len, &pos, &kptr, &klen);
         if(result && klen == 6 && memcmp(kptr, "values", 6) == 0)
         {
            UBJContainer valsObj { };

            result = ubjson_open_container(data, len, &pos, valsObj, root.elemType) && valsObj.kind == UBJMarker::object;
            while(result && ubjson_next_element(data, len, &pos, valsObj))
            {
               const char *fptr = null;
               int64 flen = 0;

               result = ubjson_read_key(data, len, &pos, &fptr, &flen);
               if(result)
               {
                  int match_idx = -1;
                  for(f = 0; f < num_fields; f++)
                     if(field_names[f] && (int64)strlen(field_names[f]) == flen && memcmp(field_names[f], fptr, (size_t)flen) == 0)
                     { match_idx = f; break; }

                  if(match_idx < 0 || !out_arrays[match_idx])
                     result = ubjson_skip_value_ex(data, len, &pos, valsObj.elemType);
                  else
                  {
                     UBJContainer depthArr { };

                     result = ubjson_open_container(data, len, &pos, depthArr, valsObj.elemType) && depthArr.kind == UBJMarker::array;
                     while(result && ubjson_next_element(data, len, &pos, depthArr))
                     {
                        if(out_present[match_idx])
                           result = ubjson_skip_value_ex(data, len, &pos, depthArr.elemType);
                        else
                        {
                           UBJContainer dObj { };
                           int entry_depth = -1;
                           bool got_data = false;

                           result = ubjson_open_container(data, len, &pos, dObj, depthArr.elemType) && dObj.kind == UBJMarker::object;
                           while(result && ubjson_next_element(data, len, &pos, dObj))
                           {
                              const char *dkptr = null;
                              int64 dklen = 0;

                              result = ubjson_read_key(data, len, &pos, &dkptr, &dklen);
                              if(result && dklen == 5 && memcmp(dkptr, "depth", 5) == 0)
                              {
                                 int64 dv = 0;
                                 result = ubjson_read_int(data, len, &pos, dObj.elemType, &dv);
                                 if(result) entry_depth = (int)dv;
                              }
                              else if(result && dklen == 4 && memcmp(dkptr, "data", 4) == 0)
                              {
                                 Array<uint64> valArr = out_validities ? out_validities[match_idx] : null;
                                 result = ubjson_read_double_array(data, len, &pos, out_arrays[match_idx], valArr, dObj.elemType);
                                 if(result) got_data = true;
                              }
                              else if(result)
                                 result = ubjson_skip_value_ex(data, len, &pos, dObj.elemType);
                           }

                           if(result)
                           {
                              if(got_data && entry_depth == target_depth)
                                 out_present[match_idx] = 1;
                              else
                              {
                                 out_arrays[match_idx].size = 0;
                                 if(out_validities && out_validities[match_idx])
                                    out_validities[match_idx].size = 0;
                              }
                           }
                        }
                     }
                  }
               }
            }
            break;
         }
         else if(result)
            result = ubjson_skip_value_ex(data, len, &pos, root.elemType);
      }
   }
   return result;
}

static const double * getChildrenWeights(DGGRS dggrs, int *outLen)
{
   static const double w3H[7] = { 1.0, 1.0/3.0, 1.0/3.0, 1.0/3.0, 1.0/3.0, 1.0/3.0, 1.0/3.0 };
   static const double w7H[13] = {
      1.0,
      11.0/12.0, 11.0/12.0, 11.0/12.0, 11.0/12.0, 11.0/12.0, 11.0/12.0,
       1.0/12.0,  1.0/12.0,  1.0/12.0,  1.0/12.0,  1.0/12.0,  1.0/12.0
   };
   if(dggrs.getMaxNeighbors() == 6)
   {
      if(dggrs.getRefinementRatio() == 3)
      {
         *outLen = 7;
         return w3H;
      }
      *outLen = 13;
      return w7H;
   }
   *outLen = 0;
   return null;
}

static void collectAncestorsAtLevel(DGGRS dggrs, DGGRSZone startZone, int targetLevel, Array<DGGRSZone> out)
{
   bool nested = dggrs.getMaxNeighbors() != 6;
   Array<DGGRSZone> stack { [ startZone ] };
   HashMap<DGGRSZone, bool> seen { };

   while(stack.count > 0)
   {
      DGGRSZone n = stack[stack.count - 1];
      HashMapIterator<DGGRSZone, bool> sIt { map = seen };
      int lvl;
      stack.size = stack.count - 1;

      if(sIt.Index(n, false))
         continue;
      seen[n] = true;

      lvl = dggrs.getZoneLevel(n);
      if(lvl == targetLevel)
      {
         out.Add(n);
         continue;
      }
      if(lvl <= targetLevel)
         continue;

      {
         DGGRSZone parents[3];
         int np = dggrs.getZoneParents(n, parents);
         int k;
         for(k = 0; k < np; k++)
         {
            if(parents[k] != nullZone)
            {
               if(!nested && !dggrs.zoneHasSubZone(parents[k], startZone))
                  continue;
               stack.Add(parents[k]);
            }
         }
      }
   }
   delete stack;
   delete seen;
}

static FieldValue makeDepthEntryFromArrays(int targetDepth, uint count, Array<double> vals, Array<uint64> validBits, bool hasNulls)
{
   if(!hasNulls)
   {
      Array<double> copy { size = count };
      if(count > 0)
         memcpy(copy.array, vals.array, count * sizeof(double));
      return makeDGGSJSONDepth(targetDepth, (int)count, copy);
   }
   else
   {
      Array<FieldValue> sampled { size = count };
      uint i;
      for(i = 0; i < count; i++)
      {
         uint word = i >> 6;
         uint64 bit = 1ULL << (i & 63);
         if(word < validBits.count && (validBits[word] & bit))
            sampled[i] = { { real }, r = vals[i] };
         else
            sampled[i] = { { nil } };
      }
      return makeDGGSJSONDepth(targetDepth, (int)count, sampled);
   }
}

private class CachedChildPacket
{
public:
   DGGRSZone rootZone;
   uint srcCount;
   Array<Array<double>> fArrs { };
   Array<Array<uint64>> fVals { };
   Array<bool> fPres { };
   HashMap<DGGRSZone, uint> srcIndex { };

   ~CachedChildPacket()
   {
      fArrs.Free();
      fVals.Free();
      fPres.Free();
   }
}


private class CachedChildPacket
{
public:
   DGGRSZone rootZone;
   uint srcCount;
   Array<Array<double>> fArrs { };
   Array<Array<uint64>> fVals { };
   Array<bool> fPres { };
   HashMap<DGGRSZone, uint> srcIndex { };

   ~CachedChildPacket()
   {
      fArrs.Free();
      fVals.Free();
      fPres.Free();
   }
}

private class OverviewWorkerThread : Thread
{
public:
   DGGSDataStore store;
   int targetRootLvl;
   int numFields;
   const char **fieldNames;
   const String dggrsUri;
   Array<BaseZoneEntry> nextBases;
   uint *nextIdx;
   Mutex idxMutex;

   uint Main()
   {
      Array<byte> rawBuf { minAllocSize = 65536 };
      Array<CachedChildPacket> cache { };

      while(true)
      {
         uint idx;
         idxMutex.Wait();
         idx = (*nextIdx)++;
         idxMutex.Release();

         if(idx >= nextBases.count)
            break;

         store.processBaseEntry(nextBases[idx], targetRootLvl,
            numFields, fieldNames, dggrsUri, rawBuf, cache);
      }

      cache.Free();
      delete cache;
      delete rawBuf;
      return 0;
   }
}

public class PackageDB : SQLiteDB
{
   SQLiteStmt stmt { };

public:
   PackageDB ::openPackage(const String path, bool forWrite)
   {
      PackageDB db = null;
      if(path && path[0])
      {
         if(forWrite)
         {
            char dirPath[MAX_LOCATION];
            StripLastDirectory(path, dirPath);
            if(dirPath[0])
               ensureDirs(dirPath);
         }
         else if(!FileExists(path).isFile)
            return null;

         db = (PackageDB)SQLiteDB::open(class(PackageDB), path, !forWrite, forWrite);
         if(db)
         {
            db.stmt.db = db;
            if(forWrite)
            {
               db.exec("PRAGMA busy_timeout=5000;");
               db.exec("PRAGMA synchronous=OFF;");
               db.exec("CREATE TABLE IF NOT EXISTS zone_data(root_zone_id TEXT PRIMARY KEY, data BLOB NOT NULL);");
               db.stmt.query = "INSERT OR REPLACE INTO zone_data(root_zone_id, data) VALUES(?,?);";
            }
            else
            {
               db.exec("PRAGMA busy_timeout=5000;");
               // db.lockingMode = "NORMAL";
               db.stmt.query = "SELECT data FROM zone_data WHERE root_zone_id = ?;";
            }
         }
      }
      return db;
   }

   bool readAndDecodeZoneBlob(DGGRS dggrs, DGGRSZone zone, FieldValue decoded)
   {
      bool result = false;
      if(dggrs)
      {
         char zone_text[256];
         dggrs.getZoneTextID(zone, zone_text);
         stmt.bind_text(1, zone_text);
         if(stmt.step() == rowReady)
         {
            const byte *blob = (const byte *)stmt.column_blob(0);
            uint64 blobLen = stmt.column_bytes(0);
            if(blob != null && blobLen > 0)
               result = decode_blob(blob, blobLen, decoded);
         }
         stmt.reset();
      }
      return result;
   }

   bool readZoneValues(DGGRS dggrs, DGGRSZone zone, Array<byte> rawBuf, int depth_idx,
      int num_fields, const char **field_names, Array<double> *out_arrays, Array<uint64> *out_validities, bool *out_present)
   {
      bool result = false;
      if(dggrs && rawBuf)
      {
         char zone_text[256];
         dggrs.getZoneTextID(zone, zone_text);
         stmt.bind_text(1, zone_text);
         if(stmt.step() == rowReady)
         {
            const byte *blob = (const byte *)stmt.column_blob(0);
            uint64 blobLen = stmt.column_bytes(0);
            if(blob != null && blobLen > 0)
            {
               const byte *ubj = blob;
               uint64 ubjLen = blobLen;
               if(blobLen >= 2 && blob[0] == 0x1f && blob[1] == 0x8b)
               {
                  ubjLen = gunzipToArray(blob, blobLen, rawBuf);
                  ubj = rawBuf.array;
               }
               if(ubj && ubjLen > 0)
                  result = ubjson_extract_dggs_values(ubj, ubjLen, depth_idx, num_fields, field_names, out_arrays, out_validities, out_present);
            }
         }
         stmt.reset();
      }
      return result;
   }

   bool zoneExists(DGGRS dggrs, DGGRSZone zone)
   {
      bool result = false;
      if(dggrs)
      {
         char zone_text[256];
         SQLiteStmt existsStmt { db = this };

         existsStmt.query = "SELECT 1 FROM zone_data WHERE root_zone_id = ?;";
         dggrs.getZoneTextID(zone, zone_text);
         existsStmt.bind_text(1, zone_text);
         if(existsStmt.step() == rowReady)
            result = true;
         delete existsStmt;
      }
      return result;
   }
}

public FieldValue makeDGGSJSONDepth(int d, int countCentroids, Array sampledValues)
{
   Map<String, FieldValue> entry { };
   Map<String, FieldValue> shape { };
   shape["count"] = { { integer }, i = countCentroids };
   shape["subZones"] = { { integer }, i = countCentroids };
   entry["depth"] = { { integer }, i = d };
   entry["shape"] = { { map, mustFree = true }, m = shape };
   entry["data"] = { { array, mustFree = true }, a = (void *)sampledValues };
   return { { map, mustFree = true }, m = entry };
}

public FieldValue makeDGGSJSONBlob(const String dggrsUri, const String zoneText, Map<String, Array<FieldValue>> fieldsMap)
{
   Map<String, FieldValue> envelope { };
   Array<FieldValue> depthNums { };
   Map<String, FieldValue> valuesObj { };

   for(fldEntries : fieldsMap)
   {
      const String fname = &fldEntries;
      int j;
      for(j = 0; j < fldEntries.count; j++)
      {
         Map<String, FieldValue> eMap = fldEntries[j].m;
         if(eMap)
         {
            int dn = (int)eMap["depth"].i;
            bool seen = false;
            int k;
            for(k = 0; k < depthNums.count; k++)
               if((int)depthNums[k].i == dn)
                  seen = true;
            if(!seen)
               depthNums.Add({ { integer }, i = dn });
         }
      }
      valuesObj[fname] = { { array, mustFree = true }, a = fldEntries };
   }

   envelope["dggrs"] = { { text, mustFree = true }, s = CopyString(dggrsUri) };
   envelope["zoneId"] = { { text, mustFree = true }, s = CopyString(zoneText) };
   envelope["depths"] = { { array, mustFree = true }, a = depthNums };
   envelope["values"] = { { map, mustFree = true }, m = valuesObj };
   envelope["$schema"] = { { text/*, mustFree = true*/ }, s = /*CopyString(*/(char *)"https://schemas.opengis.net/ogcapi/dggs/1.0/core/schemas/dggs-json/dggs-json.json"/*)*/ };
   return { { map, mustFree = true }, m = envelope };
}

// ---------------------------------------------------------------------
// DGGSDataStore
// ---------------------------------------------------------------------
public class DGGSDataStore
{
public:
   String dataRoot;
   String collection;
   char collectionDir[MAX_LOCATION];
   DGGSStoreConfig config;
   DGGRS dggrs;
   int depth;
   int maxRefinementLevel;
   Array<String> fields { };
   bool isVector;
   int groupSize;
   int deepestRoot;
   int group0Size;
   Mutex writeMutex { };

   ~DGGSDataStore()
   {
      delete config;
      delete dggrs;
      delete dataRoot;
      delete collection;
      fields.Free();
   }

   DGGSDataStore ::init(const String data_root, const String collection_name, DGGSStoreConfig cfg)
   {
      DGGSDataStore store { };
      char cfgPath[MAX_LOCATION];
      File f;
      bool ok = true;

      store.dataRoot = CopyString(data_root);
      store.collection = CopyString(collection_name);

      strcpy(store.collectionDir, store.dataRoot);
      PathCat(store.collectionDir, store.collection);

      strcpy(cfgPath, store.collectionDir);
      PathCat(cfgPath, "collection.json");

      //PrintLn("DGGSDataStore::init: dataRoot='", store.dataRoot, "' collection='", store.collection,
      //   "' collectionDir='", store.collectionDir, "' cfg=", (uintptr)cfg, " cfgExists=", FileExists(cfgPath).isFile);

      if(cfg && !FileExists(cfgPath).isFile)
      {
         ensureDirs(store.collectionDir);
         store.config = cfg;
         store.writeCollectionConfig();
      }
      else if(!FileExists(store.collectionDir).isDirectory)
      {
         PrintLn("Collection directory not found: ", store.collectionDir);
         ok = false;
      }
      else if(!FileExists(cfgPath).isFile)
      {
         PrintLn("collection.json not found at ", cfgPath);
         ok = false;
      }
      else
      {
         f = FileOpen(cfgPath, read);
         if(f)
         {
            JSONParser parser { f = f };
            DGGSStoreConfig cfgObj = null;

            if(parser.GetObject(class(DGGSStoreConfig), &cfgObj) == success)
               store.config = cfgObj;
            else
            {
               delete cfgObj;
               PrintLn("Failed to parse collection.json at ", cfgPath);
               ok = false;
            }
            delete parser;
            delete f;
         }

         else
         {
            PrintLn("Failed to open collection.json at ", cfgPath);
            ok = false;
         }
      }

      if(ok)
      {
         if(!store.config.dggrs)
         {
            PrintLn($"Missing 'dggrs' in collection config");
            ok = false;
         }
         else if(store.config.depth == 0)
         {
            PrintLn($"Missing 'depth' in collection config");
            ok = false;
         }
         else
         {
            Class cDGGRS = eSystem_FindClass(__thisModule, store.config.dggrs);
            DGGRS dggrs = !cDGGRS || !eClass_IsDerived(cDGGRS, class(DGGRS)) ? null : eInstance_New(cDGGRS);
            if(!dggrs)
            {
               PrintLn($"Could not find instantiate DGGRS ", store.config.dggrs);
               ok = false;
            }
            else
            {
               store.dggrs = dggrs;
               store.depth = store.config.depth;
               store.maxRefinementLevel = store.config.maxRefinementLevel;
               store.groupSize = store.config.groupSize;

               // call instance methods on the store handle
               store._compute_groups();
               store._compute_fields();
            }
         }
      }
      if(!ok)
         delete store;
      return store;
   }

   // ---------------- Field computation ----------------
   static bool findFirstSqlite(const String dirPath, char *outPath)
   {
      bool found = false;
      FileListing listing { directory = dirPath };
      while(!found && listing.Find())
      {
         if(listing.stats.attribs.isDirectory)
            found = findFirstSqlite(listing.path, outPath);
         else
         {
            const char *p = listing.path;
            int ln = strlen(p);
            if(ln > 7 && strcmp(p + ln - 7, ".sqlite") == 0)
            {
               strcpy(outPath, p);
               found = true;
            }
         }
      }
      listing.Stop();
      return found;
   }

   void _compute_fields()
   {
      char attrPath[MAX_LOCATION];
      char samplePkgPath[MAX_LOCATION];
      int i;
      bool foundSample = false;

      samplePkgPath[0] = '\0';

      if(fields) { fields.Free(); delete fields; }

      // Prefer collection-level attributes.sqlite
      strcpy(attrPath, collectionDir);
      PathCat(attrPath, "attributes.sqlite");
      if(FileExists(attrPath).isFile)
      {
         // open DB (null, path, readonly, writeable)
         SQLiteDB db = SQLiteDB::open(null, attrPath, true, false);
         if(db)
         {
            SQLiteStmt stmt { db = db };

            db.lockingMode = "NORMAL";
            stmt.query = "SELECT name FROM sqlite_master WHERE type='table' AND name='attributes'";

            if(stmt.step() == rowReady)
            {
               stmt.reset();
               if(stmt.queryf("PRAGMA table_info(attributes)"))
               {
                  Array<String> cols { };
                  Array<String> filtered { };

                  while(stmt.step() == rowReady)
                     cols.Add(CopyString(stmt.column_text(1)));

                  // filter out feature_id
                  for(i = 0; i < cols.count; i++)
                  {
                     const char *c = cols[i];
                     if(c != null && strcmp(c, "feature_id") != 0)
                        filtered.Add(CopyString(cols[i]));
                  }
                  cols.Free();
                  delete cols;

                  if(filtered.count > 0)
                     fields = filtered;
                  else
                     delete filtered;
               }
            }
            delete stmt;
            delete db;
         }
         isVector = true;
      }
      else
      {
         // attributes.sqlite not present -> inspect files in collectionDir using FileListing
         foundSample = findFirstSqlite(collectionDir, samplePkgPath);
         // PrintLn("_compute_fields: foundSample=", foundSample, " samplePkgPath='", samplePkgPath, "'");

         if(foundSample)
         {
            Array<String> rootIds = read_package_root_ids_from_sqlite(samplePkgPath, 1);
            if(rootIds != null)
            {
               if(rootIds.count > 0)
               {
                  SQLiteDB db = SQLiteDB::open(null, samplePkgPath, true, false);
                  if(db)
                  {
                     SQLiteStmt stmt { db = db };

                     db.lockingMode = "NORMAL";
                     stmt.query = "SELECT data FROM zone_data WHERE root_zone_id = ?";
                     {
                        String sampleRoot = rootIds[0];
                        stmt.bind_text(1, sampleRoot);
                        if(stmt.step() == rowReady)
                        {
                           const byte *blob = (const byte *)stmt.column_blob(0);
                           int blobBytes = stmt.column_bytes(0);

                           if(blob != null && blobBytes > 0)
                           {
                              // use the explicit type/m map access pattern
                              FieldValue decoded { };
                              // use the explicit type/m map access pattern

                              if(decode_blob(blob, blobBytes, decoded) && decoded.type.type == map)
                              {
                                 FieldValue fv = decoded.m["values"];
                                 if(fv.type.type == map)
                                 {
                                    Array<String> keys { minAllocSize = fv.m.count };
                                    for(v : fv.m)
                                       keys.Add(CopyString(&v));
                                    if(keys.count > 0)
                                       fields = keys;
                                    else
                                       delete keys;
                                 }
                              }

                              decoded.OnFree();
                           }
                        }
                     }
                     delete stmt;
                     delete db;
                  }
               }
               rootIds.Free();
               delete rootIds;
            }
         }
         isVector = false;
      }
   }

   // ---------------- Grouping logic ----------------

   void _compute_groups()
   {
      int count;
      int num_groups;

      if(groupSize == 0)
         groupSize = (config.groupSize == 0) ? 1 : config.groupSize;

      deepestRoot = Max(0, maxRefinementLevel - depth);
      count = deepestRoot + 1;
      num_groups = (count + groupSize - 1) / groupSize;
      group0Size = count - (num_groups - 1) * groupSize;
   }

   bool _is_base_level(int level)
   {
      if(level == 0) return true;
      if(level < group0Size) return false;
      return ((level - group0Size) % groupSize) == 0;
   }

   int _base_level_for_root(int root_level)
   {
      int base_level = 0;

      if(root_level > 0 && root_level >= group0Size)
      {
         int k = (root_level - group0Size) / groupSize;
         base_level = group0Size + k * groupSize;
      }
      return base_level;
   }

   Array<DGGRSZone> _compute_ancestral_group_base_list(DGGRSZone zone)
   {
      Array<DGGRSZone> bases { };
      int current_level = dggrs.getZoneLevel(zone);

      while(true)
      {
         if(_is_base_level(current_level))
            bases.Insert(null, zone);
         zone = dggrs.getZonePrimaryParent(zone);
         if(zone == nullZone) break;
         current_level = dggrs.getZoneLevel(zone);
      }
      return bases;
   }

   String compute_package_path_for_root_zone(DGGRSZone zone, Array<DGGRSZone> base_ancestor_list)
   {
      if(zone != nullZone)
      {
         Array<String> base_texts { };
         DGGRSZone base_zone;
         int base_level;
         String base_text;
         int group_end;
         char filename[MAX_LOCATION], pkgPath[MAX_LOCATION];
         int i;
         bool freeAncestors = false;

         if(!base_ancestor_list)
         {
            base_ancestor_list = _compute_ancestral_group_base_list(zone);
            freeAncestors = true;
            //PrintLn("DGGRS: ", dggrs._class.name, " Computed the list with count = ", base_ancestor_list.count);
         }
         else
         {
            //PrintLn("Coming in WITH a list with count = ", base_ancestor_list.count);
         }

         for(i = 0; i < base_ancestor_list.count; i++)
         {
            DGGRSZone n = base_ancestor_list[i];

            if(n != nullZone)
            {
               char zoneID[256];
               dggrs.getZoneTextID(n, zoneID);
               base_texts.Add(CopyString(zoneID));
            }
         }

         base_zone = base_ancestor_list[base_ancestor_list.count - 1];
         base_level = dggrs.getZoneLevel(base_zone);
         base_text = base_texts[base_texts.count - 1];

         group_end = base_level + ((base_level == 0) ? group0Size : groupSize) - 1;

         PrintBuf(filename, sizeof(filename), base_text, "_L", group_end, ".sqlite");

         strcpy(pkgPath, collectionDir);
         for(i = 0; i < base_texts.count - 1; i++)
            PathCat(pkgPath, base_texts[i]);
         PathCat(pkgPath, filename);

         base_texts.Free();
         delete base_texts;

         if(freeAncestors)
            delete base_ancestor_list;

         return CopyString(pkgPath);
      }
      return null;
   }

   bool zone_data_exists(const String pkg_path, DGGRSZone zone)
   {
      bool result = false;

      if(FileExists(pkg_path).isFile)
      {
         SQLiteDB db = SQLiteDB::open(null, pkg_path, true, false);
         if(db)
         {
            SQLiteStmt stmt { db = db };
            char zone_text[256];

            db.lockingMode = "NORMAL";

            stmt.query = "SELECT root_zone_id FROM zone_data WHERE root_zone_id = ?";
            dggrs.getZoneTextID(zone, zone_text);
            stmt.bind_text(1, zone_text);

            if(stmt.step() == rowReady)
               result = true;

            // TODO: Re-use DB and statement when we can
            delete stmt;
            delete db;
         }
      }

      return result;
   }

   PackageDB openPackage(const String pkg_path, bool forWrite)
   {
      return PackageDB::openPackage(pkg_path, forWrite);
   }

   bool read_and_decode_zone_blob(const String pkg_path, DGGRSZone zone, FieldValue decoded)
   {
      bool result = false;
      PackageDB db = PackageDB::openPackage(pkg_path, false);
      if(db)
      {
         result = db.readAndDecodeZoneBlob(dggrs, zone, decoded);
         delete db;
      }
      return result;
   }

   bool writeCollectionConfig()
   {
      bool result = false;
      if(collectionDir[0] && config)
      {
         char cfgPath[MAX_LOCATION];
         MakeDir(collectionDir);
         strcpy(cfgPath, collectionDir);
         PathCat(cfgPath, "collection.json");
         if(!FileExists(cfgPath))
         {
            File f = FileOpen(cfgPath, write);
            if(f)
            {
               result = WriteJSONObject2(f, class(DGGSStoreConfig), config, 0, keepCase);
               delete f;
            }
         }
         else
            result = true;
      }
      return result;
   }


   FieldValue buildDGGSJSONFromValues(DGGRSZone zone, Map<int, Map<String, Array<FieldValue>>> collectedValues)
   {
      Map<String, Array<FieldValue>> mergedFields { };
      char dggrsUri[128];
      char zoneText[256];

      if(collectedValues)
      {
         for(valuesObj : collectedValues)
         {
            for(entries : valuesObj)
            {
               const String field = &entries;
               Array<FieldValue> dst = mergedFields[field];
               int j;
               if(!dst)
               {
                  dst = { };
                  mergedFields[CopyString(field)] = dst;
               }
               for(j = 0; j < entries.count; j++)
                  dst.Add(entries[j]);
            }
         }
      }

      sprintf(dggrsUri, "[ogc-dggrs:%s]", config.dggrs);
      dggrs.getZoneTextID(zone, zoneText);
      return makeDGGSJSONBlob(dggrsUri, zoneText, mergedFields);
   }

   bool writeZoneBlob(const String pkgPath, DGGRSZone zone, const byte * data, uint size)
   {
      bool result = false;
      if(pkgPath && data && size > 0)
      {
         writeMutex.Wait();
         {
            PackageDB pkgDB = PackageDB::openPackage(pkgPath, true);
            if(pkgDB)
            {
               char zoneText[256];
               SQLiteStmt stmt = pkgDB.stmt;
               dggrs.getZoneTextID(zone, zoneText);
               stmt.bind_text(1, zoneText);
               stmt.bind_blob(2, data, size);
               result = stmt.step() == done;
               delete pkgDB;
            }
            if(result && (!fields || !fields.count))
               _compute_fields();
         }
         writeMutex.Release();
      }
      return result;
   }

   bool writeAndEncodeZoneBlob(const String pkgPath, DGGRSZone zone, const FieldValue value, bool compress)
   {
      bool result = false;
      Array<byte> ub { minAllocSize = 65536 };
      if(ubjson_encode(value, ub, true, true) && ub.count > 0)
      {
         if(compress)
         {
            byte * gz = null;
            uint64 gzSize = gzip(ub.array, ub.count, &gz);
            if(gz && gzSize > 0)
            {
               result = writeZoneBlob(pkgPath, zone, gz, (uint)gzSize);
               delete gz;
            }
         }
         else
            result = writeZoneBlob(pkgPath, zone, ub.array, ub.count);
      }
      delete ub;
      return result;
   }

   void writeZoneBatch(DGGRSZone baseZone, Map<DGGRSZone, FieldValue> entries, Array<DGGRSZone> baseAncestorList, const String pkgPath, bool precompressed)
   {
      String resolvedPkg = pkgPath ? CopyString(pkgPath) : compute_package_path_for_root_zone(baseZone, baseAncestorList);
      if(resolvedPkg && entries)
      {
         // PrintLn("Locking write mutex for DGGSStore ", (uintptr)this, " in thread ", GetCurrentThreadID());
         writeMutex.Wait();
         {
            PackageDB pkgDB = PackageDB::openPackage(resolvedPkg, true);
            if(pkgDB)
            {
               SQLiteStmt stmt = pkgDB.stmt;
               pkgDB.begin();
               for(dataObj : entries)
               {
                  DGGRSZone zoneObj = (DGGRSZone)&dataObj;
                  char zoneText[256];
                  dggrs.getZoneTextID(zoneObj, zoneText);

                  if(precompressed && dataObj.b)
                  {
                     Array<byte> src = dataObj.b;
                     if(src.count > 0)
                     {
                        stmt.bind_text(1, zoneText);
                        stmt.bind_blob(2, src.array, src.count);
                        stmt.step();
                        stmt.reset();
                     }
                  }
                  else
                  {
                     Array<byte> blob = toBlob(dataObj, true);
                     if(blob && blob.count > 0)
                     {
                        stmt.bind_text(1, zoneText);
                        stmt.bind_blob(2, blob.array, blob.count);
                        stmt.step();
                        stmt.reset();
                     }
                     delete blob;
                  }
               }
               pkgDB.commit();
               delete pkgDB;
            }
            if(!fields || !fields.count)
               _compute_fields();
         }
         writeMutex.Release();
      }
      delete resolvedPkg;
   }

   int getZonePrimaryChildren(DGGRSZone zone, DGGRSZone *children)
   {
      int count = 0;

      if(dggrs && children && zone != nullZone)
      {
         int maxNB = dggrs.getMaxNeighbors();
         if(maxNB == 6)
         {
            int ratio = dggrs.getRefinementRatio();
            if(ratio == 3)
            {
               int zoneLevel = dggrs.getZoneLevel(zone);
               if(zoneLevel == 0)
               {
                  uint64 zoneInt = (uint64)zone;
                  uint64 rootRhombus = (zoneInt >> 53) & 0xF;
                  children[count++] = dggrs.getZoneCentroidChild(zone);
                  if(rootRhombus != 0xA && rootRhombus != 0xB)
                  {
                     uint64 baseCleared = zoneInt & ~(uint64)0x3;
                     children[count++] = (DGGRSZone)(baseCleared | 2);
                     children[count++] = (DGGRSZone)(baseCleared | 3);
                  }
               }
               else if(dggrs.isZoneCentroidChild(zone))
                  count = dggrs.getZoneChildren(zone, children);
               else
                  children[count++] = dggrs.getZoneCentroidChild(zone);
            }
            else
            {
               count = dggrs.getZoneChildren(zone, children);
               if(count > 7)
                  count = 7;
            }
         }
         else
            count = dggrs.getZoneChildren(zone, children);
      }
      return count;
   }

   static bool _zoneIntersectsExtent(DGGRS dggrs, DGGRSZone zone, const GeoExtent bbox)
   {
      bool result = true;
      if(bbox != null && dggrs && zone != nullZone)
      {
         GeoExtent ge { };
         dggrs.getZoneWGS84Extent(zone, ge);
         result = ge.intersects(bbox);
      }
      return result;
   }

   void _collectBasesUnderLvl0(DGGRSZone lvl0, int baseLevel, bool upTo, const GeoExtent bbox, Array<BaseZoneEntry> out)
   {
      if(baseLevel > 0 && dggrs && out)
      {
         Array<BaseZoneEntry> stack { };
         DGGRSZone ch0[13];
         int n0 = getZonePrimaryChildren(lvl0, ch0), i;

         for(i = 0; i < n0; i++)
         {
            Array<DGGRSZone> anc { };
            anc.Add(lvl0);
            stack.Add({ ch0[i], anc });
         }

         while(stack.count > 0)
         {
            BaseZoneEntry item = stack[stack.count - 1];
            DGGRSZone zone = item.baseZone;
            Array<DGGRSZone> baseAncestors = item.baseAncestors;
            stack.size--;

            if(!_zoneIntersectsExtent(dggrs, zone, bbox))
            {
               delete baseAncestors;
               continue;
            }

            {
               int zoneLevel = dggrs.getZoneLevel(zone);
               if(zoneLevel == baseLevel)
               {
                  baseAncestors.Add(zone);
                  out.Add({ zone, baseAncestors });
               }
               else if(upTo && zoneLevel < baseLevel && _is_base_level(zoneLevel))
               {
                  DGGRSZone ch[13];
                  int n = getZonePrimaryChildren(zone, ch);
                  baseAncestors.Add(zone);
                  out.Add({ zone, baseAncestors });
                  for(i = 0; i < n; i++)
                  {
                     Array<DGGRSZone> copyAnc { baseAncestors };
                     stack.Add({ ch[i], copyAnc });
                  }
               }
               else
               {
                  DGGRSZone ch[13];
                  int n = getZonePrimaryChildren(zone, ch);
                  for(i = 0; i < n; i++)
                  {
                     Array<DGGRSZone> copyAnc { baseAncestors };
                     stack.Add({ ch[i], copyAnc });
                  }
                  delete baseAncestors;
               }
            }
         }
         delete stack;
      }
   }

   Array<BaseZoneEntry> listBases(int rootLevel, bool upTo, const GeoExtent bbox)
   {
      Array<BaseZoneEntry> result { };
      if(dggrs)
      {
         int baseLevel = _base_level_for_root(rootLevel);
         Array<DGGRSZone> lvl0 = dggrs.listZones(0, wholeWorld);
         if(lvl0)
         {
            if(baseLevel == 0)
            {
               for(z : lvl0)
                  result.Add({ z, null });
            }
            else
            {
               for(z : lvl0)
                  _collectBasesUnderLvl0(z, baseLevel, upTo, null, result);
            }
            delete lvl0;
         }
      }
      return result;
   }

   Array<DGGRSZone> listRootsForBase(DGGRSZone baseZone, int level, bool upTo, const GeoExtent bbox)
   {
      Array<DGGRSZone> result = null;
      if(dggrs && baseZone != nullZone)
      {
         int baseLevel = dggrs.getZoneLevel(baseZone);
         result = { };

         if(level >= baseLevel)
         {
            if((baseLevel == level || (upTo && baseLevel <= level)) && _zoneIntersectsExtent(dggrs, baseZone, bbox))
               result.Add(baseZone);

            if(level > baseLevel)
            {
               Array<DGGRSZone> stack { };
               DGGRSZone ch0[13];
               int n0 = getZonePrimaryChildren(baseZone, ch0), i;

               for(i = 0; i < n0; i++)
                  stack.Add(ch0[i]);

               while(stack.count > 0)
               {
                  DGGRSZone zone = stack[stack.count - 1];
                  int ref;
                  stack.size--;

                  ref = dggrs.getZoneLevel(zone);
                  if(upTo)
                  {
                     if(baseLevel <= ref && ref <= level && _zoneIntersectsExtent(dggrs, zone, bbox))
                        result.Add(zone);
                  }
                  else if(ref == level)
                  {
                     if(_zoneIntersectsExtent(dggrs, zone, bbox))
                        result.Add(zone);
                     continue;
                  }

                  if(ref < level)
                  {
                     DGGRSZone ch[13];
                     int n = getZonePrimaryChildren(zone, ch);
                     for(i = 0; i < n; i++)
                        stack.Add(ch[i]);
                  }
               }
               delete stack;
            }
         }
      }
      return result;
   }

private:
   // Aggregates targetRz at targetDepth from overlapping source roots at srcDepth (relDepth = 1 or multi-step)
   bool aggregateZoneFromSourceRoots(DGGRSZone targetRz, int targetDepth,
      Array<DGGRSZone> srcRoots, int srcDepth, int numFields, const char **fieldNames,
      Array<byte> rawBuf, Array<double> *outVals, Array<uint64> *outValid, bool *outHasNulls, bool *outAnyData)
   {
      Array<DGGRSZone> targetSubs = dggrs.getSubZones(targetRz, targetDepth);
      uint tcnt = targetSubs ? targetSubs.count : 0;
      int relDepth = (dggrs.getZoneLevel(srcRoots[0]) + srcDepth) - (dggrs.getZoneLevel(targetRz) + targetDepth);
      int wLen = 0;
      const double *weights = (relDepth == 1) ? getChildrenWeights(dggrs, &wLen) : null;
      double *sums;
      double *wSums;
      HashMap<DGGRSZone, bool> seenChild { };
      int f;
      uint i;

      *outAnyData = false;
      if(!targetSubs || tcnt == 0)
      {
         delete targetSubs;
         delete seenChild;
         return false;
      }

      sums = new0 double[numFields * tcnt];
      wSums = new0 double[numFields * tcnt];

      for(srcRz : srcRoots)
      {
         String srcPkg = compute_package_path_for_root_zone(srcRz, null);
         if(srcPkg)
         {
            PackageDB sdb = PackageDB::openPackage(srcPkg, false);
            if(sdb)
            {
               Array<double> *fArrs = new Array<double>[numFields];
               Array<uint64> *fVals = new Array<uint64>[numFields];
               bool *fPres = new bool[numFields];
               for(f = 0; f < numFields; f++)
               {
                  fArrs[f] = { };
                  fVals[f] = { };
                  fPres[f] = false;
               }

               if(sdb.readZoneValues(dggrs, srcRz, rawBuf, srcDepth, numFields, fieldNames, fArrs, fVals, fPres))
               {
                  Array<DGGRSZone> srcSubs = dggrs.getSubZones(srcRz, srcDepth);
                  if(srcSubs && srcSubs.count > 0)
                  {
                     uint scnt = srcSubs.count;
                     HashMap<DGGRSZone, uint> srcIndex { initSize = scnt * 2 };
                     for(i = 0; i < scnt; i++)
                        srcIndex[srcSubs[i]] = i;

                     for(i = 0; i < tcnt; i++)
                     {
                        DGGRSZone t = targetSubs[i];
                        DGGRSZone chBuf[13];
                        Array<DGGRSZone> subList = null;
                        const DGGRSZone *zPtr = null;
                        uint nZ = 0;
                        uint ci;

                        if(relDepth == 1)
                        {
                           nZ = (uint)dggrs.getZoneChildren(t, chBuf);
                           zPtr = chBuf;
                        }
                        else
                        {
                           subList = dggrs.getSubZones(t, relDepth);
                           if(subList)
                           {
                              nZ = subList.count;
                              zPtr = subList.array;
                           }
                        }

                        for(ci = 0; ci < nZ; ci++)
                        {
                           DGGRSZone cz = zPtr[ci];
                           HashMapIterator<DGGRSZone, uint> it { map = srcIndex };
                           if(it.Index(cz, false))
                           {
                              uint sIdx = it.data;
                              uint word = sIdx >> 6;
                              uint64 bit = 1ULL << (sIdx & 63);
                              double w = (weights && (int)ci < wLen) ? weights[ci] : 1.0;

                              for(f = 0; f < numFields; f++)
                              {
                                 if(fPres[f] && sIdx < fArrs[f].count)
                                 {
                                    bool ok = (!fVals[f].count) || (word < fVals[f].count && (fVals[f][word] & bit));
                                    if(ok)
                                    {
                                       sums[f * tcnt + i] += fArrs[f][sIdx] * w;
                                       wSums[f * tcnt + i] += w;
                                    }
                                 }
                              }
                           }
                        }
                        delete subList;
                     }
                     delete srcIndex;
                     delete srcSubs;
                  }
               }

               for(f = 0; f < numFields; f++)
               {
                  delete fArrs[f];
                  delete fVals[f];
               }
               delete fArrs;
               delete fVals;
               delete fPres;
               delete sdb;
            }
            delete srcPkg;
         }
      }

      {
         uint nWords = (tcnt + 63) >> 6;
         for(f = 0; f < numFields; f++)
         {
            bool fieldAny = false;
            bool fieldNulls = false;
            outVals[f].size = tcnt;
            outValid[f].size = nWords;
            if(nWords > 0)
               memset(outValid[f].array, 0, nWords * sizeof(uint64));

            for(i = 0; i < tcnt; i++)
            {
               double ws = wSums[f * tcnt + i];
               if(ws > 0.0)
               {
                  outVals[f][i] = sums[f * tcnt + i] / ws;
                  outValid[f][i >> 6] |= (1ULL << (i & 63));
                  fieldAny = true;
                  *outAnyData = true;
               }
               else
               {
                  outVals[f][i] = 0.0;
                  fieldNulls = true;
               }
            }
            outHasNulls[f] = fieldNulls;
            if(!fieldAny)
            {
               outVals[f].size = 0;
               outValid[f].size = 0;
            }
         }
      }

      delete sums;
      delete wSums;
      delete seenChild;
      delete targetSubs;
      return *outAnyData;
   }

   void aggregateLevel0Depths(int numFields, const char **fieldNames, const String dggrsUri, Array<byte> rawBuf)
   {
      Array<BaseZoneEntry> lvl0Bases = listBases(0, false, wholeWorld);
      if(lvl0Bases)
      {
         int dStart = Min(depth, maxRefinementLevel);
         Array<CachedChildPacket> cache { };
         HashMap<DGGRSZone, uint> childIndex { initSize = 600000 };
         int wLen = 0;
         const double *weights = getChildrenWeights(dggrs, &wLen);
         int f, d;

         for(bEntry : lvl0Bases)
         {
            String pkg0 = compute_package_path_for_root_zone(bEntry.baseZone, bEntry.baseAncestors);
            if(pkg0)
            {
               Array<double> **dVals = new Array<double> *[dStart + 1];
               Array<uint64> **dValid = new Array<uint64> *[dStart + 1];
               bool **dNulls = new bool *[dStart + 1];
               bool okStart = false;

               for(d = 0; d <= dStart; d++)
               {
                  dVals[d] = new Array<double>[numFields];
                  dValid[d] = new Array<uint64>[numFields];
                  dNulls[d] = new bool[numFields];
                  for(f = 0; f < numFields; f++)
                  {
                     dVals[d][f] = { };
                     dValid[d][f] = { };
                     dNulls[d][f] = false;
                  }
               }

               if(maxRefinementLevel > depth)
               {
                  okStart = aggregateFromChildren(bEntry.baseZone, dStart, numFields, fieldNames,
                     rawBuf, cache, dVals[dStart], dValid[dStart], dNulls[dStart]);
               }
               else if(FileExists(pkg0).isFile)
               {
                  PackageDB db0 = PackageDB::openPackage(pkg0, false);
                  if(db0)
                  {
                     bool *fPres = new bool[numFields];
                     for(f = 0; f < numFields; f++)
                        fPres[f] = false;
                     okStart = db0.readZoneValues(dggrs, bEntry.baseZone, rawBuf, dStart,
                        numFields, fieldNames, dVals[dStart], dValid[dStart], fPres);
                     for(f = 0; f < numFields; f++)
                        if(fPres[f] && dValid[dStart][f].count > 0)
                           dNulls[dStart][f] = true;
                     delete fPres;
                     delete db0;
                  }
               }

               if(okStart)
               {
                  Map<String, Array<FieldValue>> fieldsMap { };
                  Map<DGGRSZone, FieldValue> batchMap { };
                  bool anyField = false;

                  for(d = dStart - 1; d >= 0; d--)
                  {
                     Array<DGGRSZone> subsParent = dggrs.getSubZones(bEntry.baseZone, d);
                     Array<DGGRSZone> subsChild = dggrs.getSubZones(bEntry.baseZone, d + 1);
                     if(subsParent && subsChild)
                     {
                        uint pCnt = subsParent.count;
                        uint cCnt = subsChild.count;
                        uint nWords = (pCnt + 63) >> 6;
                        uint i;

                        childIndex.RemoveAll();
                        for(i = 0; i < cCnt; i++)
                           childIndex[subsChild[i]] = i;

                        {
                           HashMapIterator<DGGRSZone, uint> it { map = childIndex };

                           for(f = 0; f < numFields; f++)
                           {
                              if(dVals[d + 1][f].count > 0)
                              {
                                 bool fieldNulls = false;
                                 dVals[d][f].size = pCnt;
                                 dValid[d][f].size = nWords;
                                 if(nWords > 0)
                                    memset(dValid[d][f].array, 0, nWords * sizeof(uint64));

                                 for(i = 0; i < pCnt; i++)
                                 {
                                    DGGRSZone chBuf[13];
                                    int nCh = dggrs.getZoneChildren(subsParent[i], chBuf);
                                    double sum = 0.0, wSum = 0.0;
                                    int ci;

                                    for(ci = 0; ci < nCh; ci++)
                                    {
                                       if(it.Index(chBuf[ci], false))
                                       {
                                          uint idx = it.data;
                                          uint word = idx >> 6;
                                          uint64 bit = 1ULL << (idx & 63);
                                          bool ok = (!dValid[d + 1][f].count) ||
                                                    (word < dValid[d + 1][f].count && (dValid[d + 1][f][word] & bit));
                                          if(ok && idx < dVals[d + 1][f].count)
                                          {
                                             double w = (weights && ci < wLen) ? weights[ci] : 1.0;
                                             sum += dVals[d + 1][f][idx] * w;
                                             wSum += w;
                                          }
                                       }
                                    }

                                    if(wSum > 0.0)
                                    {
                                       dVals[d][f][i] = sum / wSum;
                                       dValid[d][f][i >> 6] |= (1ULL << (i & 63));
                                    }
                                    else
                                    {
                                       dVals[d][f][i] = 0.0;
                                       fieldNulls = true;
                                    }
                                 }
                                 dNulls[d][f] = fieldNulls;
                              }
                           }
                        }
                     }
                     delete subsParent;
                     delete subsChild;
                  }

                  for(f = 0; f < numFields; f++)
                  {
                     if(dVals[dStart][f].count > 0)
                     {
                        Array<FieldValue> depthEntries { size = dStart + 1 };
                        for(d = 0; d <= dStart; d++)
                        {
                           uint cnt = dVals[d][f].count;
                           depthEntries[d] = makeDepthEntryFromArrays(d, cnt, dVals[d][f], dValid[d][f], dNulls[d][f]);
                        }
                        fieldsMap[fields[f]] = depthEntries;
                        anyField = true;
                     }
                  }

                  if(anyField)
                  {
                     char rzText[256];
                     FieldValue blobVal;
                     dggrs.getZoneTextID(bEntry.baseZone, rzText);
                     blobVal = makeDGGSJSONBlob(dggrsUri, rzText, fieldsMap);
                     batchMap[bEntry.baseZone] = blobVal;
                     writeZoneBatch(bEntry.baseZone, batchMap, bEntry.baseAncestors, pkg0, false);
                  }

                  batchMap.Free();
                  delete batchMap;
                  delete fieldsMap;
               }

               for(d = 0; d <= dStart; d++)
               {
                  for(f = 0; f < numFields; f++)
                  {
                     delete dVals[d][f];
                     delete dValid[d][f];
                  }
                  delete dVals[d];
                  delete dValid[d];
                  delete dNulls[d];
               }
               delete dVals;
               delete dValid;
               delete dNulls;
            }
            delete pkg0;
            delete bEntry.baseAncestors;
         }

         delete childIndex;
         cache.Free();
         delete cache;
         delete lvl0Bases;
      }
   }

   void aggregateRootLevelStep(int targetRootLvl, int numFields,
      const char **fieldNames, const String dggrsUri, Array<byte> rawBuf)
   {
      Array<BaseZoneEntry> nextBases = listBases(targetRootLvl, false, wholeWorld);
      Mutex idxMutex { };
      Array<OverviewWorkerThread> workers { };

      if(nextBases && nextBases.count > 0)
      {
         int64 nCPUs = getNumCPUs();
         int nThreads = Min(16, Min(nCPUs > 0 ? nCPUs : 1, (int)nextBases.count));

         if(nThreads <= 1)
         {
            Array<CachedChildPacket> cache { };
            processBaseEntry(nextBases[0], targetRootLvl, numFields, fieldNames, dggrsUri, rawBuf, cache);
            cache.Free();
            delete cache;
         }
         else
         {
            uint nextIdx = 0;
            int t;
            workers.size = nThreads;
            for(t = 0; t < nThreads; t++)
            {
               OverviewWorkerThread w {
                  store = this,
                  targetRootLvl = targetRootLvl,
                  numFields = numFields,
                  fieldNames = fieldNames,
                  dggrsUri = dggrsUri,
                  nextBases = nextBases,
                  nextIdx = &nextIdx,
                  idxMutex = idxMutex
               };
               incref w;
               workers[t] = w;
               w.Create();
            }
            for(t = 0; t < nThreads; t++)
            {
               workers[t].Wait();
               delete workers[t];
            }
         }
      }

      delete workers;
      delete idxMutex;
      delete nextBases;
   }

   bool aggregateStoredRoots(DGGRSZone targetRootZone, int targetDepth,
      const DGGRSZone *rootZones, int numRoots, int sourceDepth,
      int numFields, const char **fieldNames, Array<byte> rawBuf,
      Array<CachedChildPacket> cache,
      Array<double> *outVals, Array<uint64> *outValid, bool *outHasNulls)
   {
      uint subsCount = (uint)dggrs.countSubZones(targetRootZone, targetDepth);
      Array<DGGRSZone> subs = dggrs.getSubZones(targetRootZone, targetDepth);
      double *sums;
      double *counts;
      int wLen = 0;
      const double *weights = getChildrenWeights(dggrs, &wLen);
      bool anyData = false;
      int r, f;
      uint si;

      if(!subs || subsCount == 0 || numRoots <= 0)
      {
         delete subs;
         return false;
      }

      sums = new0 double[numFields * subsCount];
      counts = new0 double[numFields * subsCount];

      for(r = 0; r < numRoots; r++)
      {
         DGGRSZone rootZone = rootZones[r];
         CachedChildPacket pkt;

         if(rootZone == nullZone)
            continue;

         pkt = getCachedChildPacket(rootZone, sourceDepth, numFields, fieldNames, rawBuf, cache);
         if(!pkt)
            continue;

         {
            HashMapIterator<DGGRSZone, uint> it { map = pkt.srcIndex };

            for(si = 0; si < subsCount; si++)
            {
               DGGRSZone cBuf[13];
               int nZ = dggrs.getZoneChildren(subs[si], cBuf);

               for(f = 0; f < numFields; f++)
               {
                  double sum, cnt;
                  int zi;

                  if(!pkt.fPres[f] || pkt.fArrs[f].count == 0)
                     continue;

                  sum = sums[f * subsCount + si];
                  cnt = counts[f * subsCount + si];

                  for(zi = 0; zi < nZ; zi++)
                  {
                     if(it.Index(cBuf[zi], false))
                     {
                        uint idx = it.data;
                        uint word = idx >> 6;
                        uint64 bit = 1ULL << (idx & 63);
                        bool ok = (!pkt.fVals[f].count) || (word < pkt.fVals[f].count && (pkt.fVals[f][word] & bit));
                        if(ok && idx < pkt.fArrs[f].count)
                        {
                           double w = (weights && zi < wLen) ? weights[zi] : 1.0;
                           sum += pkt.fArrs[f][idx] * w;
                           cnt += w;
                        }
                     }
                  }

                  sums[f * subsCount + si] = sum;
                  counts[f * subsCount + si] = cnt;
               }
            }
         }
      }

      {
         uint nWords = (subsCount + 63) >> 6;
         for(f = 0; f < numFields; f++)
         {
            bool fieldNulls = false;
            outVals[f].size = subsCount;
            outValid[f].size = nWords;
            if(nWords > 0)
               memset(outValid[f].array, 0, nWords * sizeof(uint64));

            for(si = 0; si < subsCount; si++)
            {
               double cnt = counts[f * subsCount + si];
               if(cnt > 0.0)
               {
                  outVals[f][si] = sums[f * subsCount + si] / cnt;
                  outValid[f][si >> 6] |= (1ULL << (si & 63));
                  anyData = true;
               }
               else
               {
                  outVals[f][si] = 0.0;
                  fieldNulls = true;
               }
            }
            outHasNulls[f] = fieldNulls;
         }

         if(!anyData)
         {
            for(f = 0; f < numFields; f++)
            {
               outVals[f].size = 0;
               outValid[f].size = 0;
            }
         }
      }

      delete sums;
      delete counts;
      delete subs;
      return anyData;
   }

   bool aggregateFromChildren(DGGRSZone rootZone, int zoneDepth,
      int numFields, const char **fieldNames, Array<byte> rawBuf,
      Array<CachedChildPacket> cache,
      Array<double> *outVals, Array<uint64> *outValid, bool *outHasNulls)
   {
      DGGRSZone children[13];
      int nCh = dggrs.getZoneChildren(rootZone, children);
      return aggregateStoredRoots(rootZone, zoneDepth, children, nCh, depth,
         numFields, fieldNames, rawBuf, cache, outVals, outValid, outHasNulls);
   }
private:
   CachedChildPacket getCachedChildPacket(DGGRSZone rootZone, int sourceDepth,
      int numFields, const char **fieldNames, Array<byte> rawBuf, Array<CachedChildPacket> cache)
   {
      uint ci;
      CachedChildPacket pkt = null;
      int f;

      for(ci = 0; ci < cache.count; ci++)
      {
         if(cache[ci].rootZone == rootZone)
         {
            pkt = cache[ci];
            if(ci + 1 < cache.count)
               cache.Move((IteratorPointer)(cache.array + ci), (IteratorPointer)(cache.array + cache.count - 1));
            return pkt;
         }
      }

      {
         int rLvl = dggrs.getZoneLevel(rootZone);
         int bLvl = _base_level_for_root(rLvl);
         Array<DGGRSZone> candBases { };
         String primaryPkg = compute_package_path_for_root_zone(rootZone, null);
         int pass;

         collectAncestorsAtLevel(dggrs, rootZone, bLvl, candBases);

         for(pass = 0; pass < 1 + (int)candBases.count && !pkt; pass++)
         {
            String tryPkg = (pass == 0) ? primaryPkg : compute_package_path_for_root_zone(candBases[pass - 1], null);
            if(tryPkg && (pass == 0 || !primaryPkg || strcmp(tryPkg, primaryPkg) != 0) && FileExists(tryPkg).isFile)
            {
               PackageDB sdb = PackageDB::openPackage(tryPkg, false);
               if(sdb)
               {
                  CachedChildPacket cand = CachedChildPacket { rootZone = rootZone };
                  cand.fArrs.size = numFields;
                  cand.fVals.size = numFields;
                  cand.fPres.size = numFields;

                  for(f = 0; f < numFields; f++)
                  {
                     cand.fArrs[f] = { };
                     cand.fVals[f] = { };
                     cand.fPres[f] = false;
                  }

                  if(sdb.readZoneValues(dggrs, rootZone, rawBuf, sourceDepth, numFields, fieldNames,
                     cand.fArrs.array, cand.fVals.array, cand.fPres.array))
                  {
                     Array<DGGRSZone> sourceSubs = dggrs.getSubZones(rootZone, sourceDepth);
                     if(sourceSubs && sourceSubs.count > 0)
                     {
                        uint scnt = sourceSubs.count;
                        uint i;
                        cand.srcCount = scnt;
                        cand.srcIndex.initSize = scnt * 3;
                        for(i = 0; i < scnt; i++)
                           cand.srcIndex[sourceSubs[i]] = i;
                        delete sourceSubs;

                        pkt = cand;
                        incref pkt;
                        if(cache.count >= 10)
                           cache.Delete((IteratorPointer)cache.array);
                        cache.Add(pkt);
                     }
                  }

                  if(!pkt)
                     delete cand;
                  delete sdb;
               }
            }
            if(pass > 0)
               delete tryPkg;
         }

         delete primaryPkg;
         delete candBases;
      }

      return pkt;
   }

   void processBaseEntry(BaseZoneEntry bEntry, int targetRootLvl, int numFields,
      const char **fieldNames, const String dggrsUri, Array<byte> rawBuf, Array<CachedChildPacket> cache)
   {
      String dstPkgPath = compute_package_path_for_root_zone(bEntry.baseZone, bEntry.baseAncestors);
      Array<DGGRSZone> candTargets = listRootsForBase(bEntry.baseZone, targetRootLvl, false, wholeWorld);
      int f;

      if(dstPkgPath && candTargets && candTargets.count > 0)
      {
         Map<DGGRSZone, FieldValue> batchMap { };
         Array<double> *outVals = new Array<double>[numFields];
         Array<uint64> *outValid = new Array<uint64>[numFields];
         bool *outHasNulls = new bool[numFields];

         for(f = 0; f < numFields; f++)
         {
            outVals[f] = { };
            outValid[f] = { };
         }

         for(targetRz : candTargets)
         {
            for(f = 0; f < numFields; f++)
            {
               outVals[f].size = 0;
               outValid[f].size = 0;
               outHasNulls[f] = false;
            }

            if(aggregateFromChildren(targetRz, depth, numFields, fieldNames, rawBuf, cache, outVals, outValid, outHasNulls))
            {
               Map<String, Array<FieldValue>> fieldsMap { };
               uint tcnt = (uint)dggrs.countSubZones(targetRz, depth);
               char rzText[256];
               FieldValue blobVal;

               dggrs.getZoneTextID(targetRz, rzText);

               for(f = 0; f < numFields; f++)
                  if(outVals[f].count > 0)
                     fieldsMap[fields[f]] = { [ makeDepthEntryFromArrays(depth, tcnt, outVals[f], outValid[f], outHasNulls[f]) ] };

               blobVal = makeDGGSJSONBlob(dggrsUri, rzText, fieldsMap);
               batchMap[targetRz] = blobVal;
               delete fieldsMap;

               if(batchMap.count >= 16)
               {
                  writeZoneBatch(bEntry.baseZone, batchMap, bEntry.baseAncestors, dstPkgPath, false);
                  batchMap.Free();
               }
            }
         }

         if(batchMap.count > 0)
            writeZoneBatch(bEntry.baseZone, batchMap, bEntry.baseAncestors, dstPkgPath, false);

         if(batchMap.count > 0)
            writeZoneBatch(bEntry.baseZone, batchMap, bEntry.baseAncestors, dstPkgPath, false);
         batchMap.Free();
         delete batchMap;

         for(f = 0; f < numFields; f++)
         {
            delete outVals[f];
            delete outValid[f];
         }
         delete outVals;
         delete outValid;
         delete outHasNulls;
      }

      delete candTargets;
      delete dstPkgPath;
      delete bEntry.baseAncestors;
   }

public:
   void aggregateOverviews()
   {
      int numFields, lvl, f;
      char **fieldNames;
      char dggrsUri[128];
      Array<byte> rawBuf { minAllocSize = 65536 };

      if(!dggrs || depth <= 0 || maxRefinementLevel <= 0)
      {
         delete rawBuf;
         return;
      }

      if(!fields || !fields.count)
         _compute_fields();
      if(!fields || !fields.count)
      {
         delete rawBuf;
         return;
      }

      numFields = fields.count;
      fieldNames = new char *[numFields];
      for(f = 0; f < numFields; f++)
         fieldNames[f] = fields[f];
      sprintf(dggrsUri, "[ogc-dggrs:%s]", dggrs._class.name);

      // Step up 1 level at a time down to rootLevel = 1 (rootLevel = 0 is written once in aggregateLevel0Depths)
      lvl = Max(0, maxRefinementLevel - depth) - 1;
      while(lvl >= 1)
      {
         aggregateRootLevelStep(lvl, numFields, (const char **)fieldNames, dggrsUri, rawBuf);
         lvl--;
      }

      aggregateLevel0Depths(numFields, (const char **)fieldNames, dggrsUri, rawBuf);

      delete rawBuf;
      delete fieldNames;
   }
}

public Array<String> read_package_root_ids_from_sqlite(const char *pkg_path_cstr, int limit)
{
   // Declarations first
   Array<String> out { };
   int count = 0;

   if(FileExists(pkg_path_cstr).isFile)
   {
      SQLiteDB db = SQLiteDB::open(null, pkg_path_cstr, true, false);
      if(db)
      {
         SQLiteStmt stmt { db = db };

         db.lockingMode = "NORMAL";

         stmt.query = "SELECT root_zone_id FROM zone_data LIMIT ?";
         stmt.bind_int(1, limit);

         while(stmt.step() == rowReady)
         {
            const String tmp = stmt.column_text(0);
            out.Add(CopyString(tmp));
            count++;
            if(count >= limit) break;
         }
         delete stmt;
         delete db;
      }
   }

   return out;
}
