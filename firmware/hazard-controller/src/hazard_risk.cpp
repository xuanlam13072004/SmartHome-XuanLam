#include "hazard_risk.h"

void HazardRiskEvaluator::updateGasBand(const HazardInputs& inputs) {
    // A warming or faulty MQ-2 says nothing reliable (a heater that is not at
    // temperature reads far too high): the band stays as it was, 0 after
    // power-on, and the sensor fault is reported instead.
    if (inputs.mq2 != Mq2State::Ready) return;
    using namespace HazardLimits;
    const float reading = inputs.gasPercentLel;
    std::uint8_t band = 0;
    if (
        reading >= GAS_ALARM_PERCENT_LEL
        || (gasBand_ == 2 && reading >= GAS_ALARM_PERCENT_LEL - GAS_HYSTERESIS_PERCENT_LEL)
    ) {
        band = 2;
    } else if (
        reading >= GAS_WARNING_PERCENT_LEL
        || (gasBand_ >= 1 && reading >= GAS_WARNING_PERCENT_LEL - GAS_HYSTERESIS_PERCENT_LEL)
    ) {
        band = 1;
    }
    gasBand_ = band;
}

void HazardRiskEvaluator::rememberTemperature(float value, std::uint64_t nowMillis) {
    while (historyCount_ > 0) {
        const Sample& oldest = history_[historyStart_];
        if (oldest.at <= nowMillis && nowMillis - oldest.at <= HazardLimits::HEAT_RISE_WINDOW_MS) break;
        historyStart_ = (historyStart_ + 1) % HISTORY_CAPACITY;
        --historyCount_;
    }
    if (historyCount_ == HISTORY_CAPACITY) {
        historyStart_ = (historyStart_ + 1) % HISTORY_CAPACITY;
        --historyCount_;
    }
    history_[(historyStart_ + historyCount_) % HISTORY_CAPACITY] = {nowMillis, value};
    ++historyCount_;
}

bool HazardRiskEvaluator::heatRise() const {
    if (historyCount_ == 0) return false;
    float lowest = history_[historyStart_].value;
    for (std::size_t index = 1; index < historyCount_; ++index) {
        const float value = history_[(historyStart_ + index) % HISTORY_CAPACITY].value;
        if (value < lowest) lowest = value;
    }
    const float latest = history_[(historyStart_ + historyCount_ - 1) % HISTORY_CAPACITY].value;
    return latest - lowest >= HazardLimits::HEAT_RISE_C;
}

bool HazardRiskEvaluator::humiditySustained(std::uint64_t nowMillis) const {
    return humidHigh_
        && nowMillis >= humidHighSince_
        && nowMillis - humidHighSince_ >= HazardLimits::HUMIDITY_SUSTAIN_MS;
}

RiskLevel HazardRiskEvaluator::update(const HazardInputs& inputs, std::uint64_t nowMillis) {
    using namespace HazardLimits;
    updateGasBand(inputs);
    // A failed DHT11 reading keeps the heat and humidity memory as it was.
    if (inputs.dhtHealthy) {
        heatHigh_ = inputs.temperatureC >= HEAT_WARNING_C
            || (heatHigh_ && inputs.temperatureC >= HEAT_WARNING_C - HEAT_HYSTERESIS_C);
        rememberTemperature(inputs.temperatureC, nowMillis);
        if (inputs.humidityPercent >= HUMIDITY_WARNING_PERCENT) {
            if (!humidHigh_) {
                humidHigh_ = true;
                humidHighSince_ = nowMillis;
            }
        } else {
            humidHigh_ = false;
        }
    }

    if (inputs.flameDetected) return RiskLevel::Emergency;
    if (gasBand_ == 2) return RiskLevel::Alarm;
    if (inputs.mq2 != Mq2State::Ready || !inputs.dhtHealthy) return RiskLevel::SensorFault;
    if (gasBand_ == 1 || heatHigh_ || heatRise() || humiditySustained(nowMillis)) {
        return RiskLevel::Warning;
    }
    return RiskLevel::Normal;
}
