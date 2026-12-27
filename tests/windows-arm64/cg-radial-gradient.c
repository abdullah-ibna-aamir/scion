/* Ordinary detached two-circle radial shading with a nontrivial clip. */
#include <CoreGraphics/CoreGraphics.h>
#include <stdio.h>
#include <stdint.h>
#include <string.h>
#define W 20
#define H 6
#define CHECK(k) do{if(!(k)){fprintf(stderr,"cg-radial-gradient:%d\n",__LINE__);return 1;}}while(0)
static int gray(uint8_t *p,int x,int y,int s){
 p+=4*((H-1-y)*W+x);return p[0]+1>=s&&p[0]<=s+1&&p[0]==p[1]&&p[1]==p[2]&&p[3]==255;
}
static void reset(uint8_t *p){for(int i=0;i<W*H;i++){p[4*i]=51;p[4*i+1]=51;p[4*i+2]=51;p[4*i+3]=255;}}
int main(void){
 uint8_t p[W*H*4];reset(p);
 CGColorSpaceRef rgb=CGColorSpaceCreateDeviceRGB(),g=CGColorSpaceCreateDeviceGray();
 CGContextRef c=CGBitmapContextCreate(p,W,H,8,W*4,rgb,kCGImageAlphaPremultipliedLast);
 CGGradientRef gr=CGGradientCreateWithColorComponents(g,(CGFloat[]){0,1,1,1},NULL,2);CHECK(c&&gr);
 CGColorSpaceRelease(g);CGColorSpaceRelease(rgb);CGContextSetShouldAntialias(c,false);
 CGPoint o=CGPointMake(4.5,2.5);
 CGContextSetBlendMode(c,kCGBlendModeCopy);
 CGContextDrawRadialGradient(c,gr,o,2,o,6,0);
 CHECK(gray(p,4,2,51)&&gray(p,7,2,64)&&gray(p,8,2,128)&&gray(p,10,2,255)&&gray(p,11,2,51));
 reset(p);CGContextDrawRadialGradient(c,gr,o,2,o,6,kCGGradientDrawsBeforeStartLocation);
 CHECK(gray(p,4,2,0)&&gray(p,11,2,51));
 reset(p);CGContextDrawRadialGradient(c,gr,o,6,o,2,kCGGradientDrawsAfterEndLocation);
 CHECK(gray(p,4,2,255)&&gray(p,7,2,191)&&gray(p,11,2,51));
 reset(p);CGContextSaveGState(c);CGContextClipToRect(c,CGRectMake(4,0,8,H));
 CGContextTranslateCTM(c,2,0);CGContextScaleCTM(c,2,1);
 /* device x=6.5 maps to user x=2.25: t=(2.25-.25)/(1+3)=.5 */
 CGContextDrawRadialGradient(c,gr,CGPointMake(.25,2.5),0,CGPointMake(1.25,2.5),3,kCGGradientDrawsAfterEndLocation);
 CHECK(gray(p,3,2,51)&&gray(p,6,2,128)&&gray(p,11,2,255)&&gray(p,12,2,51));CGContextRestoreGState(c);
 CGContextRelease(c);CGGradientRelease(gr);
 puts("PASS cg-radial-gradient: rings, inward/outward extensions, moving circles, transformed clip and Copy exclusion");return 0;
}
