#include "../src/Features/Downloads/FBPQualityPolicy.h"
#include <assert.h>
#include <stdio.h>

int main(void) {
    const FBPQuality hd = {720,720,false,4000000};
    const FBPQuality full = {1080,1080,false,3500000};
    const FBPQuality convert = {1080,1080,true,5000000};
    const FBPQuality lowerLabel = {1080,720,false,2100000};
    const FBPQuality highRate = {1080,1080,false,6000000};
    const FBPQuality uhd = {2160,2160,true,9000000};
    assert(FBPPreferQuality(convert,hd));
    assert(!FBPPreferQuality(hd,convert));
    assert(FBPPreferQuality(full,convert));
    assert(FBPPreferQuality(convert,lowerLabel));
    assert(FBPPreferQuality(highRate,full));
    assert(!FBPPreferQuality(full,full));
    assert(FBPPreferQuality(uhd,full));
    assert(!FBPRefreshCompatible(hd,full));
    assert(!FBPRefreshCompatible(lowerLabel,full));
    assert(!FBPRefreshCompatible(convert,full));
    assert(FBPRefreshCompatible(full,convert));
    assert(FBPRefreshCompatible(full,full));
    puts("12 quality checks passed");
    return 0;
}
