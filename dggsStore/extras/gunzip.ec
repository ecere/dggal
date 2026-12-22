#ifdef EC_STATIC
#define STATIC static
#else
#define STATIC
#endif

import STATIC "ecrt"

#include <zlib.h>

uint64 gunzip(const byte * buffer, uint64 size, byte ** uncompressed)
{
   uint64 result = 0;

   *uncompressed = null;
   if(buffer && size >= 18)
   {
      z_stream zStream = { 0 };
      int r = inflateInit2(&zStream, 16);
      if(r == Z_OK)
      {
         result = *(uint32*)(buffer + size - 4);
         *uncompressed = new byte[result];
         zStream.next_in = (byte *)buffer;
         zStream.avail_in = (uint)size;
         zStream.next_out = *uncompressed;
         zStream.avail_out = (uint)result;

         r = inflate(&zStream, Z_FINISH);
         if(r != Z_STREAM_END)
            delete *uncompressed, result = 0;
         inflateEnd(&zStream);
      }
   }
   return result;
}

uint64 gzip(const byte * buffer, uint64 size, byte ** compressed)
{
   uint64 result = 0;

   *compressed = null;
   if(buffer && size > 0)
   {
      z_stream zStream = { 0 };
      int r = deflateInit2(&zStream, Z_DEFAULT_COMPRESSION, Z_DEFLATED, 16 + MAX_WBITS, 8, Z_DEFAULT_STRATEGY);
      if(r == Z_OK)
      {
         uLong bound = deflateBound(&zStream, (uLong)size);
         *compressed = new byte[bound];
         zStream.next_in = (byte *)buffer;
         zStream.avail_in = (uInt)size;
         zStream.next_out = *compressed;
         zStream.avail_out = (uInt)bound;

         r = deflate(&zStream, Z_FINISH);
         if(r == Z_STREAM_END)
            result = (uint64)zStream.total_out;
         else
         {
            delete *compressed;
            result = 0;
         }
         deflateEnd(&zStream);
      }
   }
   return result;
}

uint64 gunzipToArray(const byte * buffer, uint64 size, Array<byte> outBuf)
{
   uint64 result = 0;
   if(buffer && size >= 18 && outBuf)
   {
      z_stream zStream = { 0 };
      if(inflateInit2(&zStream, 16) == Z_OK)
      {
         uint32 uncompSize = *(uint32 *)(buffer + size - 4);
         if(outBuf.minAllocSize < uncompSize)
            outBuf.minAllocSize = uncompSize;
         outBuf.size = uncompSize;

         zStream.next_in = (byte *)buffer;
         zStream.avail_in = (uint)size;
         zStream.next_out = outBuf.array;
         zStream.avail_out = uncompSize;

         if(inflate(&zStream, Z_FINISH) == Z_STREAM_END)
            result = uncompSize;
         else
            outBuf.size = 0;
         inflateEnd(&zStream);
      }
   }
   return result;
}
