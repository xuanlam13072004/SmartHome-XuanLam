#pragma once

#include <array>
#include <cstddef>
#include <cstdint>

#include "hazard_state_machine.h"

// Risk thresholds of the kitchen safety system. The Simulator's virtual
// firmware uses the same values (device-simulator HAZARD_LIMITS) and
// docs/architecture/simulator-models.md section 6.1 gives the source of each.
namespace HazardLimits {

// EN 50194-1 domestic gas alarms: typically 10-20 % LEL; 10 % LEL is also the
// NIOSH IDLH of LPG. A band clears 2 points below its threshold so sensor
// noise cannot make it chatter (assumption).
inline constexpr float GAS_WARNING_PERCENT_LEL = 10.0F;
inline constexpr float GAS_ALARM_PERCENT_LEL = 20.0F;
inline constexpr float GAS_HYSTERESIS_PERCENT_LEL = 2.0F;

// 50 C (EN 54-5 class A1 maximum application temperature, also the top of the
// DHT11 range) - 2 C (DHT11 accuracy) - 8.3 C/min x 30 s (largest DHT11 lag at
// the rate-of-rise criterion) = 43.9 C, rounded down to the 1 C resolution.
inline constexpr float HEAT_WARNING_C = 43.0F;
inline constexpr float HEAT_HYSTERESIS_C = 1.0F;

// UL 521 / FM 3210 rate-of-rise: 8.3 C (15 F) per minute; DHT11 steps are 1 C.
inline constexpr float HEAT_RISE_C = 8.0F;
inline constexpr std::uint32_t HEAT_RISE_WINDOW_MS = 60'000;

// The DHT11 tops out at 90 %RH; held there for 10 minutes the air is near
// condensation, which the MQ-2 datasheet warns reduces its sensitivity.
inline constexpr float HUMIDITY_WARNING_PERCENT = 90.0F;
inline constexpr std::uint32_t HUMIDITY_SUSTAIN_MS = 600'000;

}  // namespace HazardLimits

enum class Mq2State : std::uint8_t {
    WarmingUp,
    Ready,
    Fault,
};

// One sensor sample (the firmware samples every SENSOR_INTERVAL_MS).
struct HazardInputs {
    bool flameDetected = false;
    Mq2State mq2 = Mq2State::WarmingUp;
    float gasPercentLel = 0.0F;
    bool dhtHealthy = false;
    float temperatureC = 0.0F;
    float humidityPercent = 0.0F;
};

// Risk level from the sensors, in this order: a flame is an emergency, the MQ-2
// alarm band an alarm even while another sensor is unhealthy, then a sensor
// fault, then a warning (gas warning band, heat, fast heat rise, sustained
// humidity), else normal. Heat and humidity only ever raise a warning: an
// incident is opened by gas (alarm) or a flame only.
class HazardRiskEvaluator {
public:
    RiskLevel update(const HazardInputs& inputs, std::uint64_t nowMillis);

    // 0 below the warning band, 1 warning band, 2 alarm band.
    std::uint8_t gasBand() const { return gasBand_; }
    bool heatHigh() const { return heatHigh_; }
    bool heatRise() const;
    bool humiditySustained(std::uint64_t nowMillis) const;

private:
    struct Sample {
        std::uint64_t at = 0;
        float value = 0.0F;
    };
    // The 60 s rise window at one sample per 2 s, with room for a faster loop.
    static constexpr std::size_t HISTORY_CAPACITY = 64;

    std::uint8_t gasBand_ = 0;
    bool heatHigh_ = false;
    std::array<Sample, HISTORY_CAPACITY> history_{};
    std::size_t historyStart_ = 0;
    std::size_t historyCount_ = 0;
    bool humidHigh_ = false;
    std::uint64_t humidHighSince_ = 0;

    void updateGasBand(const HazardInputs& inputs);
    void rememberTemperature(float value, std::uint64_t nowMillis);
};
