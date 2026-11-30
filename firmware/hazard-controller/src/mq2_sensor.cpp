#include "mq2_sensor.h"

#include <algorithm>
#include <cmath>

float mq2ResistanceRatio(float outputMillivolts, float supplyMillivolts) {
    if (!(outputMillivolts > 0.0F) || !(supplyMillivolts > 0.0F)) return -1.0F;
    const float output = std::min(outputMillivolts, supplyMillivolts * 0.999F);
    return (supplyMillivolts - output) / output;
}

float mq2PercentLel(float rsOverRl, float r0OverRl) {
    using namespace Mq2Curve;
    if (!(rsOverRl > 0.0F) || !(r0OverRl > 0.0F)) return NAN;
    const float logRatio = std::log10(rsOverRl / r0OverRl);
    const float logPpm = (logRatio - LPG_LOG10_RATIO) / LPG_SLOPE + LPG_LOG10_PPM;
    const float percent = std::pow(10.0F, logPpm) / LEL_PPM * 100.0F;
    const float top = RANGE_TOP_PPM / LEL_PPM * 100.0F;
    return std::clamp(percent, 0.0F, top);
}

bool Mq2Calibrator::add(float rsOverRl) {
    if (r0_ > 0.0F) return true;
    if (!(rsOverRl > 0.0F) || !std::isfinite(rsOverRl)) return false;
    sum_ += rsOverRl;
    ++count_;
    if (count_ < needed_) return false;
    r0_ = (sum_ / static_cast<float>(count_)) / Mq2Curve::CLEAN_AIR_RATIO;
    return true;
}
