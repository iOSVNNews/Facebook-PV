// SPDX-License-Identifier: GPL-3.0-or-later
// Colour choice for signs and small words over a wallpaper. Plain C, so that the
// same code runs in a desktop check.
#pragma once
#include <math.h>

typedef struct { float r, g, b; } PVRGB;

static inline float pvLin(float c) { return c <= .03928f ? c/12.92f : powf((c+.055f)/1.055f,2.4f); }
static inline float pvLum(PVRGB c) { return .2126f*pvLin(c.r) + .7152f*pvLin(c.g) + .0722f*pvLin(c.b); }
static inline float pvContrast(float a, float b) { return (fmaxf(a,b)+.05f)/(fminf(a,b)+.05f); }
static inline void pvToHSL(PVRGB c, float *h, float *s, float *l) {
    float mx = fmaxf(c.r,fmaxf(c.g,c.b)), mn = fminf(c.r,fminf(c.g,c.b)), d = mx-mn;
    *l = (mx+mn)/2; *h = 0; *s = 0;
    if (d < 1e-5f) return;
    *s = d/(1-fabsf(2**l-1)+1e-5f);
    if (mx == c.r) *h = fmodf((c.g-c.b)/d+6,6); else if (mx == c.g) *h = (c.b-c.r)/d+2; else *h = (c.r-c.g)/d+4;
    *h *= 60;
}
static inline PVRGB pvFromHSL(float h, float s, float l) {
    float c = (1-fabsf(2*l-1))*s, x = c*(1-fabsf(fmodf(h/60,2)-1)), m = l-c/2;
    PVRGB o = {0,0,0};
    if (h < 60) o = (PVRGB){c,x,0}; else if (h < 120) o = (PVRGB){x,c,0}; else if (h < 180) o = (PVRGB){0,c,x};
    else if (h < 240) o = (PVRGB){0,x,c}; else if (h < 300) o = (PVRGB){x,0,c}; else o = (PVRGB){c,0,x};
    return (PVRGB){o.r+m,o.g+m,o.b+m};
}
// px: RGBA rows of a small copy of the wallpaper. The glass over it is dark or light
// with the theme; `accent` (hue in degrees, or -1) is the colour the person chose.
static inline PVRGB pvPickInk(const unsigned char *px, int count, int dark, int dimmed, float accent) {
    float sr = 0, sg = 0, sb = 0, weight = 0, bins[32] = {0};
    PVRGB mean = {0,0,0};
    for (int i = 0; i < count; i++) {
        PVRGB c = {px[4*i]/255.f,px[4*i+1]/255.f,px[4*i+2]/255.f};
        mean.r += c.r/count; mean.g += c.g/count; mean.b += c.b/count;
        float k = fmaxf(c.r,fmaxf(c.g,c.b))-fminf(c.r,fminf(c.g,c.b));
        sr += c.r*k; sg += c.g*k; sb += c.b*k; weight += k;
        // What a row really shows: the picture, dimmed if asked, under the theme's glass.
        float f = dimmed ? .7f : 1, t = dark ? .1f : .95f, a = dark ? .3f : .45f;
        PVRGB seen = {c.r*f*(1-a)+t*a,c.g*f*(1-a)+t*a,c.b*f*(1-a)+t*a};
        int bin = (int)(pvLum(seen)*31.99f);
        bins[bin < 0 ? 0 : bin > 31 ? 31 : bin] += 1.f/count;
    }
    // The bright end for light signs, the dark end for dark ones.
    float edge = 0, sum = 0;
    if (dark) { for (int i = 31; i >= 0; i--) { sum += bins[i]; if (sum >= .12f) { edge = (i+.5f)/32; break; } } }
    else for (int i = 0; i < 32; i++) { sum += bins[i]; if (sum >= .12f) { edge = (i+.5f)/32; break; } }
    float h = 212, s, l, hue;
    if (accent >= 0) h = accent;
    else if (weight/count > .07f) {   // a picture with a colour of its own: take the opposite one
        pvToHSL((PVRGB){sr/weight,sg/weight,sb/weight},&hue,&s,&l);
        h = fmodf(hue+180,360);
        if (h > 62 && h < 150) h = 158;   // sour greens read as an error
    }
    l = dark ? .66f : .42f;
    PVRGB ink = pvFromHSL(h,.95f,l);
    for (int i = 0; i < 24 && pvContrast(pvLum(ink),edge) < 4.5f; i++) {
        l += dark ? .012f : -.012f;
        if (l > .9f || l < .16f) break;
        ink = pvFromHSL(h,.95f,l);
    }
    return ink;
}

// Blue becomes `hue`, equally bright to the eye; the grey of small words leans towards it.
// 1 when the colour was changed.
static inline int pvTurnBlue(PVRGB *color, float hue, int greys) {
    PVRGB was = *color;
    float h, s, l, spread = fmaxf(was.r,fmaxf(was.g,was.b)) - fminf(was.r,fminf(was.g,was.b));
    pvToHSL(was,&h,&s,&l);
    if (spread > .22f && h > 203 && h < 230 && s > .45f) {
        float want = pvLum(was), lo = .06f, hi = .96f;
        s = fminf(s,.92f);
        for (int i = 0; i < 14; i++) {   // brightness grows with l: halve the gap
            float mid = (lo + hi) / 2;
            if (pvLum(pvFromHSL(hue,s,mid)) > want) hi = mid; else lo = mid;
        }
        *color = pvFromHSL(hue,s,(lo + hi) / 2);
        return 1;
    }
    if (greys && spread < .07f && l > .56f && l < .82f) {
        PVRGB ink = pvFromHSL(hue,.8f,l);
        const float k = .16f;
        color->r = was.r * (1-k) + ink.r * k; color->g = was.g * (1-k) + ink.g * k; color->b = was.b * (1-k) + ink.b * k;
        return 1;
    }
    return 0;
}
