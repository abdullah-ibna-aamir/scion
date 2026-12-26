/* Portable companion oracle producer. Compile on a build host and compare the
 * emitted 17-plane membership bytes with the pinned font's external cmap.
 * Never pass external font inputs: this is only for Scion's bundled fonts. */
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#define STBTT_STATIC
#define STB_TRUETYPE_IMPLEMENTATION
#include "../../src/appkit/fonts/stb_truetype.h"
#include "../../src/appkit/fonts/cmap_ranges.h"
#include "../../src/foundation/charsetplanes.h"
typedef struct {stbtt_fontinfo f;MWCPSet s;size_t candidates;} Coverage;
static void span(void *v,unsigned from,unsigned to) {
    Coverage *c=v;c->candidates+=to-from+1;
    for(unsigned cp=from;cp<=to;cp++)
        if(!(cp>=0xd800 && cp<=0xdfff) && stbtt_FindGlyphIndex(&c->f,(int)cp))
            mw_cp_range(&c->s,cp,1,1);
}
int main(int argc,char **argv) {
    if(argc!=3)return 2;
    FILE *in=fopen(argv[1],"rb");if(!in)return 2;
    if(fseek(in,0,SEEK_END))return 2;long n=ftell(in);if(n<=0 || fseek(in,0,SEEK_SET))return 2;
    unsigned char *font=malloc((size_t)n);if(!font || fread(font,1,n,in)!=(size_t)n)return 2;fclose(in);
    Coverage c={0};if(!stbtt_InitFont(&c.f,font,0) || c.f.index_map<0 || c.f.index_map>=n)return 2;
    int offset=c.f.index_map;mw_cmap_ranges(font+offset,(size_t)(n-offset),span,&c);
    FILE *out=fopen(argv[2],"wb");if(!out)return 2;
    for(unsigned p=0;p<MW_CP_PLANES;p++)for(unsigned i=0;i<MW_CP_BYTES;i++)if(fputc(mw_cp_byte(&c.s,p,i),out)==EOF)return 2;
    if(fclose(out))return 2;
    printf("Selected cmap format %u, range candidates %zu\n",mw_cm16(font+offset),c.candidates);
    mw_cp_free(&c.s);free(font);return 0;
}
