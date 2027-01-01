#include "pitch_detector.h"
#include <math.h>

// Estimate cycles from upward crossings of the fitted pitch trend. Require a
// swing on both sides to distinguish vibrato from jitter around the mean.
static void vibrato(const double *t, const double *m, int a, int b, double mean, VoiceReport *r) {
    double tc = 0, xx = 0, xy = 0;
    for (int i=a; i<b; ++i) tc += t[i] - t[a];
    tc = t[a] + tc / (b-a);
    for (int i=a; i<b; ++i) {
        double x = t[i]-tc;
        xx += x*x;
        xy += x*(m[i]-mean);
    }
    if (xx <= 0) return;
    double last = 0, previous = 0, high = 0, low = 0;
    double sum = 0, squares = 0, swing = 0;
    int armed = 0, started = 0, cycles = 0, total = 0;
    for (int i=a; i<b; ++i) {
        double y = 100*(m[i]-mean-(t[i]-tc)*xy/xx);
        high = fmax(high,y);
        low = fmin(low,y);
        if (y < -6) armed = 1;
        if (armed && y >= 0 && previous < 0) {
            double at = t[i] - (t[i]-t[i-1])*y/(y-previous);
            if (started) {
                double dt = at-last;
                ++total;
                if (dt >= 1.0/9 && dt <= 1.0/3 && high >= 6) {
                    sum += dt;
                    squares += dt*dt;
                    swing += high-low;
                    ++cycles;
                }
            }
            started = 1;
            last = at;
            high = y;
            low = 0;
            armed = 0;
        }
        previous = y;
    }
    if (cycles < 3 || cycles*5 < total*4 || sum < r->duration*0.55) return;
    double cv = sqrt(fmax(0,cycles*squares/(sum*sum)-1));
    if (cv > 0.30) return;
    r->rate = cycles/sum;
    r->depth = swing/(2*cycles);
    r->period_cv = cv*100;
}

VoiceReport voice_analyze(const double *t, const double *m, int n) {
    VoiceReport r = {0};
    if (!t || !m) return r;
    int best = 0, end = 0;
    for (int a=0; a<n;) {
        if (!isfinite(m[a]) || !isfinite(t[a])) { ++a; continue; }
        double mean = m[a], variance = 0;
        int b=a+1;
        while (b<n && isfinite(m[b]) && t[b]>t[b-1] && t[b]-t[b-1] <= 0.09 &&
               fabs(m[b]-mean) <= 0.85) {
            double delta = m[b]-mean;
            mean += delta/(b-a+1);
            variance += delta*(m[b]-mean);
            ++b;
        }
        double seconds = t[b-1]-t[a];
        if (seconds >= 0.25 && b-a >= 5) {
            if (!r.notes || mean < r.low) r.low = mean;
            if (!r.notes || mean > r.high) r.high = mean;
            ++r.notes;
            if (seconds > r.duration) {
                best = a;
                end = b;
                r.start = t[a];
                r.duration = seconds;
                r.pitch = mean;
                r.deviation = 100*sqrt(fmax(0,variance/(b-a)));
            }
        }
        a=b;
    }
    if (r.duration >= 1) vibrato(t,m,best,end,r.pitch,&r);
    return r;
}
