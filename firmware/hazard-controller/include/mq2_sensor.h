#pragma once

#include <cstdint>

// MQ-2 (Zhengzhou Winsen) reading as % LEL of LPG, the unit the catalog's
// `gas_level` and the Simulator use.
//
// The module's AO pin is the voltage over its load resistor RL, in series with
// the sensing resistor Rs: Vout = Vc * RL / (Rs + RL), so Rs/RL = (Vc - Vout) / Vout.
// The datasheet's sensitivity chart gives Rs/R0 for each gas. R0 is learnt once
// in clean air, where Rs/R0 = 9.83, so RL never has to be known.
namespace Mq2Curve {

inline constexpr float CLEAN_AIR_RATIO = 9.83F;
// LPG line of the chart (log-log): Rs/R0 = 1.62 at 200 ppm, slope -0.47.
inline constexpr float LPG_LOG10_PPM = 2.30103F;
inline constexpr float LPG_LOG10_RATIO = 0.21F;
inline constexpr float LPG_SLOPE = -0.47F;
// LEL of LPG: 1.9 % by volume (butane; propane 2.1 %; OSHA/NIOSH), the lower
// value for safety.
inline constexpr float LEL_PPM = 19'000.0F;
// Datasheet range 300-10 000 ppm: nothing above 52.6 % LEL is reported.
inline constexpr float RANGE_TOP_PPM = 10'000.0F;

}  // namespace Mq2Curve

// Rs/RL for an AO voltage, or a negative value when there is no usable
// voltage. At or above the supply (a saturated input) Rs is taken as nearly 0,
// which reads as the top of the range.
float mq2ResistanceRatio(float outputMillivolts, float supplyMillivolts);

// % LEL of LPG for Rs/RL and the learnt R0/RL, between 0 and the top of the
// range (52.6 % LEL); NaN when either value is unusable.
float mq2PercentLel(float rsOverRl, float r0OverRl);

// Learns R0/RL from clean-air samples: their mean Rs/RL divided by 9.83.
class Mq2Calibrator {
public:
    explicit Mq2Calibrator(std::uint8_t samplesNeeded)
        : needed_(samplesNeeded == 0 ? 1 : samplesNeeded) {}

    // Adds one sample; true once enough were averaged (r0() is then valid).
    bool add(float rsOverRl);
    float r0() const { return r0_; }

private:
    std::uint8_t needed_;
    std::uint8_t count_ = 0;
    float sum_ = 0.0F;
    float r0_ = 0.0F;
};
