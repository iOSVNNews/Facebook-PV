#pragma once
#include <stdbool.h>

// Frame size is the short edge, so portrait and landscape use the same scale.
// Some renditions share frame dimensions but have different quality labels.
typedef struct {
    long edge;
    long label;
    bool convert;
    long long bitrate;
} FBPQuality;

static inline bool FBPPreferQuality(FBPQuality candidate, FBPQuality current) {
    if (candidate.edge != current.edge) return candidate.edge > current.edge;
    if (candidate.label != current.label) return candidate.label > current.label;
    if (candidate.convert != current.convert) return !candidate.convert;
    return candidate.bitrate > current.bitrate;
}

// An expiring link does not authorize a different resolution, a lower quality
// label, or a switch from stream copy to lossy encoding.
static inline bool FBPRefreshCompatible(FBPQuality fresh, FBPQuality selected) {
    if (fresh.edge != selected.edge || fresh.label != selected.label) return false;
    if (!selected.convert && fresh.convert) return false;
    return true;
}
