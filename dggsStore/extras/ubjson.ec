#ifdef EC_STATIC
#define STATIC static
#else
#define STATIC
#endif

import STATIC "ecrt"

#define GETXWORD(b) (uint16)(((b)[0] << 8) | (b)[1])
#define GETXDWORD(b) (uint32)(((b)[0] << 24) | ((b)[1] << 16) | ((b)[2] << 8) | (b)[3])
#define GETXQWORD(b) (uint64)(((uint64)(b)[0] << 56) | ((uint64)(b)[1] << 48) | ((uint64)(b)[2] << 40) | \
                     ((uint64)(b)[3] << 32) | ((uint64)(b)[4] << 24) | ((b)[5] << 16) | ((b)[6] << 8) | (b)[7])

enum UBJMarker : byte
{
   null   = 'Z',
   true_  = 'T',
   false_ = 'F',
   int8   = 'i',
   uint8  = 'U',
   int16_ = 'I',
   int32_ = 'l',
   int64_ = 'L',
   float32= 'd',
   float64= 'D',
   string = 'S',
   array  = '[',
   object = '{',
   endArr = ']',
   endObj = '}',
   type   = '$',
   count  = '#'
};

// Helpers
private static inline bool can_read(uint64 pos, uint64 need, uint64 len)
{
   return pos + need <= len;
}

static bool read_i16_be(const byte *data, uint64 len, uint64 pos, short *out)
{
   if(can_read(pos, 2, len))
   {
      *out = (short)GETXWORD(data + pos);
      return true;
   }
   return false;
}

static bool read_i32_be(const byte *data, uint64 len, uint64 pos, int *out)
{
   if(can_read(pos, 4, len))
   {
      *out = (int)GETXDWORD(data + pos);
      return true;
   }
   return false;
}

static bool read_i64_be(const byte *data, uint64 len, uint64 pos, int64 *out)
{
   if(can_read(pos, 8, len))
   {
      *out = (int64)GETXQWORD(data + pos);
      return true;
   }
   return false;
}

static bool read_double_be(const byte *data, uint64 len, uint64 pos, double *out)
{
   if(can_read(pos, 8, len))
   {
      union { double d; uint64 ui64; } v;
      v.ui64 = GETXQWORD(data + pos);
      *out = v.d;
      return true;
   }
   return false;
}

static bool read_float_be(const byte *data, uint64 len, uint64 pos, float *out)
{
   if(can_read(pos, 4, len))
   {
      union { float d; uint32 ui; } v;
      v.ui = GETXDWORD(data + pos);
      *out = v.d;
      return true;
   }
   return false;
}

// Read UBJSON integer (marker + payload) and return as int64
static bool read_ubjson_int_as_i64(const byte *data, uint64 len, uint64 *pos, int64 *out)
{
   bool result = false;
   UBJMarker m = (UBJMarker)0;
   int64 v = 0;
   char b8 = 0;
   byte ub8 = 0;
   short i16 = 0;
   int i32 = 0;
   int64 i64 = 0;

   if(*pos < len)
   {
      m = (UBJMarker)data[*pos];
      (*pos)++;

      switch(m)
      {
         case int8:
            if(can_read(*pos, 1, len))
            {
               b8 = (char)data[*pos];
               (*pos)++;
               v = (int64)b8;
               result = true;
            }
            break;

         case uint8:
            if(can_read(*pos, 1, len))
            {
               ub8 = (byte)data[*pos];
               (*pos)++;
               v = (int64)ub8;
               result = true;
            }
            break;

         case int16_:
            if(read_i16_be(data, len, *pos, &i16))
            {
               (*pos) += 2;
               v = (int64)i16;
               result = true;
            }
            break;

         case int32_:
            if(read_i32_be(data, len, *pos, &i32))
            {
               (*pos) += 4;
               v = (int64)i32;
               result = true;
            }
            break;

         case int64_:
            if(read_i64_be(data, len, *pos, &i64))
            {
               (*pos) += 8;
               v = i64;
               result = true;
            }
            break;

         default:
            result = false;
            break;
      }
   }

   if(result) *out = v;
   return result;
}

// Helper: read a UBJSON integer length.
// Expects read_ubjson_int_as_i64 to consume the numeric marker ('U','i','I','l','L')
// and its payload and advance *pos. Returns true on success and sets *out_len.
bool read_ubjson_length(const byte *data, uint64 len, uint64 *pos, int64 *out_len)
{
   byte peek;
   if (*pos >= len) return false;
   peek = data[*pos];

   if (peek == (byte)'U' || peek == (byte)'i' ||
       peek == (byte)'I' || peek == (byte)'l' ||
       peek == (byte)'L')
   {
      return read_ubjson_int_as_i64(data, len, pos, out_len);
   }

   return false;
}

static bool ubjson_parse_value(FieldValue contents, const byte *data, uint64 len, uint64 *pos)
{
   return ubjson_parse_value_ex(contents, data, len, pos, (UBJMarker)0);
}

static bool ubjson_parse_value_ex(FieldValue contents, const byte *data, uint64 len, uint64 *pos, UBJMarker override_marker)
{
   bool result = false;

   if (contents && data && pos && (override_marker || *pos < len))
   {
      UBJMarker marker = override_marker ? override_marker : (UBJMarker)data[(*pos)++];

      switch (marker)
      {
         case null:   contents = { { nil } }; result = true; break;
         case true_:  contents = { { integer }, i = 1 }; result = true; break;
         case false_: contents = { { integer }, i = 0 }; result = true; break;
         case int8:   if (can_read(*pos, 1, len)) { contents = { { integer }, i = (char)data[(*pos)++] }; result = true; } break;
         case uint8:  if (can_read(*pos, 1, len)) { contents = { { integer }, i = (byte)data[(*pos)++] }; result = true; } break;
         case int16_:  { short v;  if (read_i16_be(data, len, *pos, &v))  { *pos += 2; contents = { { integer }, i = v }; result = true; } break; }
         case int32_:  { int v;    if (read_i32_be(data, len, *pos, &v))  { *pos += 4; contents = { { integer }, i = v }; result = true; } break; }
         case int64_:  { int64 v;  if (read_i64_be(data, len, *pos, &v))  { *pos += 8; contents = { { integer }, i = v }; result = true; } break; }
         case float32: { float v;  if (read_float_be(data, len, *pos, &v))  { *pos += 4; contents = { { real }, r = v };    result = true; } break; }
         case float64: { double v; if (read_double_be(data, len, *pos, &v)) { *pos += 8; contents = { { real }, r = v };    result = true; } break; }

         case string:
         {
            int64 slen = 0;
            if (read_ubjson_length(data, len, pos, &slen) && slen >= 0 && can_read(*pos, (uint64)slen, len))
            {
               char *s = new char[(uint64)slen + 1];
               memcpy(s, data + *pos, (uint64)slen);
               s[slen] = '\0';
               *pos += (uint64)slen;
               contents = { { text, mustFree = true }, s = s };
               result = true;
            }
            break;
         }

         case array:
         case object:
         {
            UBJMarker elem_type = (UBJMarker)0;
            bool have_count = false, ok = true;
            int64 cnt = 0, i = 0;

            if (*pos < len && data[*pos] == '$')
            {
               (*pos)++;
               if (*pos < len)
                  elem_type = (UBJMarker)data[(*pos)++];
               else
                  ok = false;
            }

            if (ok && *pos < len && data[*pos] == '#')
            {
               (*pos)++;
               if (read_ubjson_length(data, len, pos, &cnt))
                  have_count = true;
               else
                  ok = false;
            }

            if (ok && marker == array)
            {
               Array<FieldValue> arr { minAllocSize = (have_count && cnt > 0) ? (int)cnt : 0 };
               while (ok && (!have_count || i < cnt))
               {
                  FieldValue elem { };
                  if (!have_count && *pos < len && data[*pos] == ']') { (*pos)++; break; }
                  if (ubjson_parse_value_ex(elem, data, len, pos, elem_type)) { arr.Add(elem); i++; }
                  else ok = false;
               }
               if (ok) { contents = { { array, mustFree = true }, a = arr }; result = true; }
               else arr.Free();
            }
            else if (ok)
            {
               Map<String, FieldValue> mp { };
               while (ok && (!have_count || i < cnt))
               {
                  int64 slen = 0;
                  if (!have_count && *pos < len && data[*pos] == '}') { (*pos)++; break; }
                  if (read_ubjson_length(data, len, pos, &slen) && slen >= 0 && can_read(*pos, (uint64)slen, len))
                  {
                     char stackKey[256];
                     char *key = (slen < sizeof(stackKey)) ? stackKey : new char[(uint64)slen + 1];
                     FieldValue val { };
                     memcpy(key, data + *pos, (uint64)slen);
                     key[slen] = '\0';
                     *pos += (uint64)slen;
                     if (ubjson_parse_value_ex(val, data, len, pos, elem_type))
                     {
                        mp[key] = val;
                        i++;
                     }
                     else
                        ok = false;
                     if (key != stackKey)
                        delete key;
                  }
                  else
                     ok = false;
               }
               if (ok) { contents = { { map, mustFree = true }, m = mp }; result = true; }
               else mp.Free();
            }
            break;
         }
      }
   }
   return result;
}

// Public API
public bool ubjson_decode(FieldValue contents, const byte *data, uint64 len)
{
   /*
   int i;
   PrintLn("Bytes:");
   for(i = 0; i < len; i++)
   {
      printf("%02X ", (int)data[i]);
      if(!((i+1) % 40)) PrintLn("");
   }
   PrintLn("");
   */
   bool result = false;

   if(data && len)
   {
      uint64 pos = 0;
      if(ubjson_parse_value(contents, data, len, &pos))
         result = true;
      else if(contents.type.mustFree)
         contents.OnFree();
   }
   return result;
}

// -------------------- Encoder --------------------
static void write_i16_be_enc(Array<byte> out, short v)
{
   out.Add((byte)((v >> 8) & 0xFF));
   out.Add((byte)(v & 0xFF));
}

static void write_i32_be_enc(Array<byte> out, int v)
{
   out.Add((byte)((v >> 24) & 0xFF));
   out.Add((byte)((v >> 16) & 0xFF));
   out.Add((byte)((v >> 8) & 0xFF));
   out.Add((byte)(v & 0xFF));
}

static void write_i64_be_enc(Array<byte> out, int64 v)
{
   out.Add((byte)((v >> 56) & 0xFF));
   out.Add((byte)((v >> 48) & 0xFF));
   out.Add((byte)((v >> 40) & 0xFF));
   out.Add((byte)((v >> 32) & 0xFF));
   out.Add((byte)((v >> 24) & 0xFF));
   out.Add((byte)((v >> 16) & 0xFF));
   out.Add((byte)((v >> 8) & 0xFF));
   out.Add((byte)(v & 0xFF));
}

static void write_double_be_enc(Array<byte> out, double d)
{
   uint64 bits = 0;
   memcpy(&bits, &d, sizeof(bits));
   write_i64_be_enc(out, (int64)bits);
}

// Write an integer value as UBJSON marker + payload (for lengths and integer values).
// Chooses the smallest marker that preserves the value and sign.
static bool write_ubjson_int(Array<byte> out, int64 v, bool isUnsigned)
{
   bool ok = false;

   if(isUnsigned)
   {
      if(v >= 0 && v <= 0xFF)
      {
         out.Add(UBJMarker::uint8);
         out.Add((byte)(v & 0xFF));
         ok = true;
      }
      else if(v >= -0x8000 && v <= 0x7FFF)
      {
         out.Add(UBJMarker::int16_);
         write_i16_be_enc(out, (short)v);
         ok = true;
      }
      else if(v >= -0x80000000LL && v <= 0x7FFFFFFFLL)
      {
         out.Add(UBJMarker::int32_);
         write_i32_be_enc(out, (int)v);
         ok = true;
      }
      else
      {
         out.Add(UBJMarker::int64_);
         write_i64_be_enc(out, v);
         ok = true;
      }
   }
   else
   {
      if(v >= -0x80 && v <= 0x7F)
      {
         out.Add(UBJMarker::int8);
         out.Add((byte)(char)v);
         ok = true;
      }
      else if(v >= -0x8000 && v <= 0x7FFF)
      {
         out.Add(UBJMarker::int16_);
         write_i16_be_enc(out, (short)v);
         ok = true;
      }
      else if(v >= -0x80000000LL && v <= 0x7FFFFFFFLL)
      {
         out.Add(UBJMarker::int32_);
         write_i32_be_enc(out, (int)v);
         ok = true;
      }
      else
      {
         out.Add(UBJMarker::int64_);
         write_i64_be_enc(out, v);
         ok = true;
      }
   }

   return ok;
}

// Encode a C string (no NUL) as UBJSON string: 'S' + length (UBJSON int) + bytes
static bool encode_string(const char *s, uint64 slen, Array<byte> out)
{
   bool ok = false;
   if(s == null && slen == 0) return false;
   out.Add(UBJMarker::string);
   if(!write_ubjson_int(out, (int64)slen, false)) return false;
   {
      uint64 k;
      for(k = 0; k < slen; k++) out.Add((byte)s[k]);
   }
   ok = true;
   return ok;
}

// Choose smallest UBJSON integer marker for a FieldValue integer
static bool encode_integer_value(const FieldValue fv, Array<byte> out, bool omit_marker)
{
   bool ok = false;
   int64 v = fv.i;
   bool isUnsigned = fv.type.isUnsigned;

   if(isUnsigned)
   {
      if(v >= 0 && v <= 0xFF)
      {
         if(!omit_marker) out.Add(UBJMarker::uint8);
         out.Add((byte)(v & 0xFF));
         return true;
      }
   }

   if(v >= -0x80 && v <= 0x7F)
   {
      if(!omit_marker) out.Add(UBJMarker::int8);
      out.Add((byte)(char)v);
      ok = true;
   }
   else if(v >= -0x8000 && v <= 0x7FFF)
   {
      if(!omit_marker) out.Add(UBJMarker::int16_);
      write_i16_be_enc(out, (short)v);
      ok = true;
   }
   else if(v >= -0x80000000LL && v <= 0x7FFFFFFFLL)
   {
      if(!omit_marker) out.Add(UBJMarker::int32_);
      write_i32_be_enc(out, (int)v);
      ok = true;
   }
   else
   {
      if(!omit_marker) out.Add(UBJMarker::int64_);
      write_i64_be_enc(out, v);
      ok = true;
   }

   return ok;
}

// Determine UBJSON marker for a FieldValue (used for typed containers).
static byte marker_for_fieldvalue(const FieldValue fv)
{
   byte m = 0;
   switch(fv.type.type)
   {
      case nil:    m = (byte)UBJMarker::null; break;
      case integer:
      {
         int64 v = fv.i;
         if(fv.type.isUnsigned && v >= 0 && v <= 0xFF) m = (byte)UBJMarker::uint8;
         else if(v >= -0x80 && v <= 0x7F) m = (byte)UBJMarker::int8;
         else if(v >= -0x8000 && v <= 0x7FFF) m = (byte)UBJMarker::int16_;
         else if(v >= -0x80000000LL && v <= 0x7FFFFFFFLL) m = (byte)UBJMarker::int32_;
         else m = (byte)UBJMarker::int64_;
         break;
      }
      case real:   m = (byte)UBJMarker::float64; break;
      case text:   m = (byte)UBJMarker::string; break;
      case array:  m = (byte)UBJMarker::array; break;
      case map:    m = (byte)UBJMarker::object; break;
      default:     m = 0; break;
   }
   return m;
}

// Check if array is homogeneous and return the marker (0 if not homogeneous)
static byte detect_homogeneous_array(const Array<FieldValue> arr)
{
   byte m = 0;
   int j;
   if(arr.count == 0) return 0;
   m = marker_for_fieldvalue(arr[0]);
   if(m == 0) return 0;
   for(j = 1; j < arr.count; j++)
   {
      if(marker_for_fieldvalue(arr[j]) != m) return 0;
   }
   return m;
}

// Check if map values are homogeneous (iterate values with for(v : mp))
// NOTE: parameter is non-const to avoid discarded-qualifier warning from the Map iterator implementation.
static byte detect_homogeneous_map_values(Map<String, FieldValue> mp)
{
   byte m = 0;
   bool first = true;

   if(mp.count == 0) return 0;

   for(v : mp)
   {
      if(first)
      {
         m = marker_for_fieldvalue(v);
         if(m == 0) return 0;
         first = false;
      }
      else
      {
         if(marker_for_fieldvalue(v) != m) return 0;
      }
   }

   return m;
}

// Helper: write raw bytes of a C string into the output array
static bool write_raw_bytes(Array<byte> out, const char *buf, uint64 n)
{
   uint64 t = 0;
   if (buf == null && n != 0) return false;
   for (t = 0; t < n; ++t) out.Add((byte)buf[t]);
   return true;
}

// Recursive encoder
// - keys in objects are encoded per UBJSON spec: S marker omitted for names.
//   We write the key length as a numeric element (optimized form) then the raw bytes.
static bool ubjson_encode_value(const FieldValue fv, Array<byte> out, bool use_typed, bool use_counted, bool omit_marker)
{
   bool result = false;
   int j = 0;
   byte hom = 0;
   const char *s = null;
   uint64 slen = 0;
   const char *key = null;
   uint64 klen = 0;

   switch (fv.type.type)
   {
      case nil:
      {
         if(!omit_marker) out.Add(UBJMarker::null);
         result = true;
         break;
      }

      case integer:
      {
         result = encode_integer_value(fv, out, omit_marker);
         break;
      }

      case real:
      {
         if(!omit_marker) out.Add(UBJMarker::float64);
         write_double_be_enc(out, fv.r);
         result = true;
         break;
      }

      case text:
      {
         if (fv.s == null) { result = false; break; }
         s = fv.s;
         slen = strlen(s);
         if(!omit_marker)
            result = encode_string(s, slen, out); // encode_string writes S + length + bytes
         else
            result = write_ubjson_int(out, (int64)slen, false) && write_raw_bytes(out, s, slen);
         break;
      }

      case array:
      {
         if(fv.a && fv.a._class == class(Array<double>))
         {
            Array<double> dArr = (Array<double>)fv.a;
            uint64 count = dArr.count;

            if(!omit_marker)
               out.Add(UBJMarker::array);

            if(use_typed && count > 0)
            {
               out.Add(UBJMarker::type);
               out.Add(UBJMarker::float64);
            }

            if(use_counted)
            {
               out.Add(UBJMarker::count);
               result = write_ubjson_int(out, (int64)count, (bool)0);
            }
            else
               result = (bool)1;

            if(result && count > 0)
            {
               if(use_typed)
               {
                  uint64 bytes = count * 8;
                  uint64 offset = out.size;
                  uint64 *dst;
                  uint64 i;

                  if(out.minAllocSize < offset + bytes)
                     out.minAllocSize = (uint)(offset + bytes);
                  out.size = (uint)(offset + bytes);
                  dst = (uint64 *)(out.array + offset);

                  for(i = 0; i < count; i++)
                  {
                     uint64 v;
                     memcpy(&v, &dArr.array[i], 8);
                     dst[i] = __builtin_bswap64(v);
                  }
               }
               else
               {
                  for(j = 0; j < count; j++)
                  {
                     out.Add(UBJMarker::float64);
                     write_double_be_enc(out, dArr.array[j]);
                  }
               }
            }

            if(result && !use_counted)
               out.Add(UBJMarker::endArr);
         }
         else
         {
            Array<FieldValue> arr = fv.a;

            if(!omit_marker) out.Add(UBJMarker::array);

            hom = 0;
            if (use_typed && arr.count > 0) hom = detect_homogeneous_array(arr);

            if (hom != 0)
            {
               out.Add(UBJMarker::type);
               out.Add(hom);
            }

            if (use_counted)
            {
               out.Add(UBJMarker::count);
               if (!write_ubjson_int(out, (int64)arr.count, false)) { arr.Free(); return false; }
            }

            if (!use_counted)
            {
               for (j = 0; j < arr.count; j++)
               {
                  if (!ubjson_encode_value(arr[j], out, use_typed, use_counted, hom != 0)) { arr.Free(); return false; }
               }
               out.Add(UBJMarker::endArr);
            }
            else
            {
               for (j = 0; j < arr.count; j++)
               {
                  if (!ubjson_encode_value(arr[j], out, use_typed, use_counted, hom != 0)) { arr.Free(); return false; }
               }
            }

            result = true;
         }
         break;
      }

      case map:
      {
         Map<String, FieldValue> mp = fv.m;

         if(!omit_marker) out.Add(UBJMarker::object);

         hom = 0;
         if (use_typed && mp.count > 0) hom = detect_homogeneous_map_values(mp);

         if (hom != 0)
         {
            out.Add(UBJMarker::type);
            out.Add(hom);
         }

         if (use_counted)
         {
            out.Add(UBJMarker::count);
            if (!write_ubjson_int(out, (int64)mp.count, false)) { mp.Free(); return false; }
         }

         if (!use_counted)
         {
            for(v : mp)
            {
               key = &v;
               if (key == null) { mp.Free(); return false; }
               klen = strlen(key);

               // write key length as numeric element (optimized form)
               if (!write_ubjson_int(out, (int64)klen, false)) { mp.Free(); return false; }

               // write raw key bytes (no 'S' marker)
               if (!write_raw_bytes(out, key, klen)) { mp.Free(); return false; }

               if (!ubjson_encode_value(v, out, use_typed, use_counted, hom != 0)) { mp.Free(); return false; }
            }
            out.Add(UBJMarker::endObj);
         }
         else
         {
            for(v : mp)
            {
               key = &v;
               if (key == null) { mp.Free(); return false; }
               klen = strlen(key);

               if (!write_ubjson_int(out, (int64)klen, false)) { mp.Free(); return false; }
               if (!write_raw_bytes(out, key, klen)) { mp.Free(); return false; }
               if (!ubjson_encode_value(v, out, use_typed, use_counted, hom != 0)) { mp.Free(); return false; }
            }
         }

         result = true;
         break;
      }

      default:
      {
         result = false;
         break;
      }
   }

   return result;
}

// Public encoder
public bool ubjson_encode(const FieldValue fv, Array<byte> out, bool use_typed_containers, bool use_counted_containers)
{
   bool ok = false;
   if(out == null) return false;
   ok = ubjson_encode_value(fv, out, use_typed_containers, use_counted_containers, false);
   return ok;
}

bool ubjson_skip_value_ex(const byte *data, uint64 len, uint64 *pos, UBJMarker override_marker)
{
   bool result = false;

   if(data && pos && (override_marker || *pos < len))
   {
      UBJMarker marker = override_marker ? override_marker : (UBJMarker)data[(*pos)++];

      switch(marker)
      {
         case null:
         case true_:
         case false_:
            result = true;
            break;
         case int8:
         case uint8:
            if(*pos + 1 <= len)
            {
               *pos += 1;
               result = true;
            }
            break;
         case int16_:
            if(*pos + 2 <= len)
            {
               *pos += 2;
               result = true;
            }
            break;
         case int32_:
         case float32:
            if(*pos + 4 <= len)
            {
               *pos += 4;
               result = true;
            }
            break;
         case int64_:
         case float64:
            if(*pos + 8 <= len)
            {
               *pos += 8;
               result = true;
            }
            break;
         case string:
         {
            int64 slen = 0;

            if(read_ubjson_length(data, len, pos, &slen) && slen >= 0 && *pos + (uint64)slen <= len)
            {
               *pos += (uint64)slen;
               result = true;
            }
            break;
         }
         case array:
         case object:
         {
            UBJMarker elem_type = (UBJMarker)0;
            bool have_count = false;
            int64 cnt = 0, i = 0;

            result = true;
            if(*pos < len && data[*pos] == '$')
            {
               (*pos)++;
               result = *pos < len;
               if(result)
                  elem_type = (UBJMarker)data[(*pos)++];
            }

            if(result && *pos < len && data[*pos] == '#')
            {
               (*pos)++;
               result = read_ubjson_length(data, len, pos, &cnt);
               have_count = result;
            }

            //if(result && have_count && cnt >= 0 && elem_type)
            if(marker == UBJMarker::array && result && have_count && cnt >= 0 && elem_type)
            {
               uint64 elemSize = 0;

               if(elem_type == int8 || elem_type == uint8) elemSize = 1;
               else if(elem_type == int16_) elemSize = 2;
               else if(elem_type == int32_ || elem_type == float32) elemSize = 4;
               else if(elem_type == int64_ || elem_type == float64) elemSize = 8;

               if(elemSize > 0)
               {
                  uint64 bytes = (uint64)cnt * elemSize;

                  result = *pos + bytes <= len;
                  if(result)
                     *pos += bytes;
                  break;
               }
            }

            while(result && (!have_count || i < cnt))
            {
               if(!have_count && *pos < len && data[*pos] == (marker == UBJMarker::array ? ']' : '}'))
               {
                  (*pos)++;
                  break;
               }
               if(marker == UBJMarker::object)
               {
                  int64 klen = 0;

                  result = read_ubjson_length(data, len, pos, &klen) && klen >= 0 && *pos + (uint64)klen <= len;
                  if(result)
                     *pos += (uint64)klen;
               }
               if(result)
               {
                  result = ubjson_skip_value_ex(data, len, pos, elem_type);
                  if(result)
                     i++;
               }
            }
            break;
         }
      }
   }
   return result;
}

struct UBJContainer
{
   UBJMarker kind;      // UBJMarker::object or UBJMarker::array
   UBJMarker elemType;  // 0 if untyped
   bool haveCount;
   int64 count;
   int64 index;
};

bool ubjson_open_container(const byte *data, uint64 len, uint64 *pos, UBJContainer c, UBJMarker overrideMarker)
{
   bool result = false;

   if(data && pos && c && (overrideMarker || *pos < len))
   {
      UBJMarker m = overrideMarker ? overrideMarker : (UBJMarker)data[(*pos)++];
      if(m == UBJMarker::object || m == UBJMarker::array)
      {
         c.kind = m;
         c.elemType = (UBJMarker)0;
         c.haveCount = false;
         c.count = 0;
         c.index = 0;
         result = true;

         if(*pos < len && data[*pos] == '$')
         {
            (*pos)++;
            result = *pos < len;
            if(result)
               c.elemType = (UBJMarker)data[(*pos)++];
         }
         if(result && *pos < len && data[*pos] == '#')
         {
            (*pos)++;
            result = read_ubjson_length(data, len, pos, &c.count);
            c.haveCount = result;
         }
      }
   }
   return result;
}

bool ubjson_next_element(const byte *data, uint64 len, uint64 *pos, UBJContainer c)
{
   bool result = false;

   if(data && pos && c && (!c.haveCount || c.index < c.count))
   {
      char closeChar = (c.kind == UBJMarker::array) ? ']' : '}';
      if(!c.haveCount && *pos < len && data[*pos] == closeChar)
         (*pos)++;
      else
      {
         c.index++;
         result = true;
      }
   }
   return result;
}

bool ubjson_read_key(const byte *data, uint64 len, uint64 *pos, const char **outKey, int64 *outLen)
{
   bool result = read_ubjson_length(data, len, pos, outLen) && *outLen >= 0 && *pos + (uint64)*outLen <= len;
   if(result)
   {
      *outKey = (const char *)(data + *pos);
      *pos += (uint64)*outLen;
   }
   return result;
}

bool ubjson_read_int(const byte *data, uint64 len, uint64 *pos, UBJMarker overrideMarker, int64 *outVal)
{
   bool result = false;

   if(data && pos && outVal && (overrideMarker || *pos < len))
   {
      UBJMarker m = overrideMarker ? overrideMarker : (UBJMarker)data[(*pos)++];
      if(m == int8 && *pos + 1 <= len) { *outVal = (char)data[(*pos)++]; result = true; }
      else if(m == uint8 && *pos + 1 <= len) { *outVal = (byte)data[(*pos)++]; result = true; }
      else if(m == int16_) { short sv; result = read_i16_be(data, len, *pos, &sv); if(result) { *outVal = sv; *pos += 2; } }
      else if(m == int32_) { int iv; result = read_i32_be(data, len, *pos, &iv); if(result) { *outVal = iv; *pos += 4; } }
      else if(m == int64_) { result = read_i64_be(data, len, *pos, outVal); if(result) *pos += 8; }
   }
   return result;
}

bool ubjson_read_double_array(const byte *data, uint64 len, uint64 *pos, Array<double> outArr, Array<uint64> outValidity, UBJMarker overrideMarker)
{
   bool result = false;

   if(outValidity)
      outValidity.size = 0;

   if(data && pos && outArr && (overrideMarker || *pos < len))
   {
      UBJContainer c { };

      result = ubjson_open_container(data, len, pos, c, overrideMarker) && c.kind == UBJMarker::array;
      if(result && c.haveCount && c.count >= 0 &&
         (c.elemType == float64 || c.elemType == float32 || c.elemType == int32_))
      {
         uint64 elemSize = (c.elemType == float64) ? 8 : 4;
         uint64 bytes = (uint64)c.count * elemSize;

         result = *pos + bytes <= len;
         if(result)
         {
            double *dst;
            int64 i;

            if(outArr.minAllocSize < (uint)c.count)
               outArr.minAllocSize = (uint)c.count;
            outArr.size = (uint)c.count;
            dst = outArr.array;

            if(c.elemType == float64)
            {
               const uint64 *src = (const uint64 *)(data + *pos);

               for(i = 0; i < c.count; i++)
               {
                  uint64 v = __builtin_bswap64(src[i]);
                  memcpy(&dst[i], &v, 8);
               }
            }
            else if(c.elemType == float32)
            {
               const uint32 *src = (const uint32 *)(data + *pos);

               for(i = 0; i < c.count; i++)
               {
                  uint32 v = __builtin_bswap32(src[i]);
                  float fv;
                  memcpy(&fv, &v, 4);
                  dst[i] = (double)fv;
               }
            }
            else
            {
               const uint32 *src = (const uint32 *)(data + *pos);

               for(i = 0; i < c.count; i++)
                  dst[i] = (double)(int32)__builtin_bswap32(src[i]);
            }

            *pos += bytes;
         }
      }
      else if(result)
      {
         int64 i = 0;

         if(c.haveCount && c.count > 0 && outArr.minAllocSize < (uint)c.count)
            outArr.minAllocSize = (uint)c.count;
         outArr.size = 0;

         while(result && ubjson_next_element(data, len, pos, c))
         {
            result = c.elemType || *pos < len;
            if(result)
            {
               UBJMarker m = c.elemType ? c.elemType : (UBJMarker)data[(*pos)++];
               double val = 0;
               bool isNull = false;

               if(m == float64)
               {
                  result = read_double_be(data, len, *pos, &val);
                  if(result) *pos += 8;
               }
               else if(m == float32)
               {
                  float fv;
                  result = read_float_be(data, len, *pos, &fv);
                  if(result) { val = fv; *pos += 4; }
               }
               else if(m == int32_)
               {
                  int iv;
                  result = read_i32_be(data, len, *pos, &iv);
                  if(result) { val = iv; *pos += 4; }
               }
               else if(m == int16_)
               {
                  short sv;
                  result = read_i16_be(data, len, *pos, &sv);
                  if(result) { val = sv; *pos += 2; }
               }
               else if(m == int8)
               {
                  result = *pos + 1 <= len;
                  if(result) val = (char)data[(*pos)++];
               }
               else if(m == uint8)
               {
                  result = *pos + 1 <= len;
                  if(result) val = (byte)data[(*pos)++];
               }
               else if(m == int64_)
               {
                  int64 lv;
                  result = read_i64_be(data, len, *pos, &lv);
                  if(result) { val = (double)lv; *pos += 8; }
               }
               else if(m == true_)
                  val = 1;
               else if(m == false_)
                  val = 0;
               else if(m == null)
                  isNull = true;
               else
                  result = false;

               if(result)
               {
                  if(isNull && outValidity)
                  {
                     uint wordIdx = (uint)(i >> 6);
                     if(outValidity.count <= wordIdx)
                     {
                        uint prev = outValidity.size;
                        uint newSize = (c.haveCount && c.count > 0) ? (uint)((c.count + 63) >> 6) : (wordIdx + 1);
                        outValidity.size = newSize;
                        memset(outValidity.array + prev, 0xFF, (newSize - prev) * sizeof(uint64));
                     }
                     outValidity.array[wordIdx] &= ~((uint64)1 << (i & 63));
                  }
                  outArr.Add(val);
                  i++;
               }
            }
         }
         if(result && outValidity && !c.haveCount && outValidity.size > 0)
         {
            uint totalWords = (uint)((i + 63) >> 6);
            if(outValidity.size < totalWords)
            {
               uint prev = outValidity.size;
               outValidity.size = totalWords;
               memset(outValidity.array + prev, 0xFF, (totalWords - prev) * sizeof(uint64));
            }
         }
      }
   }
   /*if(!result)
      PrintLn("[UBJ-FAIL] pos=", *pos, " len=", len, " byte=", *pos < len ? (int)data[*pos] : -1);
   else
      PrintLn("[UBJ-Suceed] pos=", *pos, " len=", len, " byte=", *pos < len ? (int)data[*pos] : -1);*/
   return result;
}
