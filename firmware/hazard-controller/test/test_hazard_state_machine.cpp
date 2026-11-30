#include <unity.h>

#include <cmath>

#include "hazard_risk.h"
#include "hazard_state_machine.h"
#include "mq2_sensor.h"

void setUp() {}
void tearDown() {}

void test_alarm_sounds_then_returns_after_bounded_mute() {
    HazardSirenController controller;
    controller.setRisk(RiskLevel::Alarm, 1'000, 10'000);
    TEST_ASSERT_EQUAL(
        static_cast<int>(AudibleState::Sounding),
        static_cast<int>(controller.snapshot().audible)
    );

    TEST_ASSERT_EQUAL(
        static_cast<int>(SirenCommandResult::Applied),
        static_cast<int>(controller.mute(60, 1'000, 10'000))
    );
    TEST_ASSERT_EQUAL_UINT64(1'060, controller.snapshot().muteUntilEpochSeconds);

    controller.tick(1'061, 71'000);
    TEST_ASSERT_EQUAL(
        static_cast<int>(AudibleState::Sounding),
        static_cast<int>(controller.snapshot().audible)
    );
    TEST_ASSERT_EQUAL_UINT64(0, controller.snapshot().muteUntilEpochSeconds);
}

void test_invalid_mute_duration_is_rejected() {
    HazardSirenController controller;
    controller.setRisk(RiskLevel::Alarm, 1'000, 10'000);
    TEST_ASSERT_EQUAL(
        static_cast<int>(SirenCommandResult::InvalidDuration),
        static_cast<int>(controller.mute(120, 1'000, 10'000))
    );
    TEST_ASSERT_TRUE(HazardSirenController::isAllowedMuteDuration(1800));
    TEST_ASSERT_FALSE(HazardSirenController::isAllowedMuteDuration(30));
}

void test_standby_siren_can_be_muted_before_a_hazard() {
    HazardSirenController controller;
    controller.setRisk(RiskLevel::Normal, 1'000, 10'000);
    TEST_ASSERT_EQUAL(
        static_cast<int>(SirenCommandResult::Applied),
        static_cast<int>(controller.mute(180, 1'000, 10'000))
    );
    TEST_ASSERT_EQUAL(
        static_cast<int>(AudibleState::Muted),
        static_cast<int>(controller.snapshot().audible)
    );
    TEST_ASSERT_EQUAL_UINT64(1'180, controller.snapshot().muteUntilEpochSeconds);

    controller.setRisk(RiskLevel::Emergency, 1'010, 20'000);
    TEST_ASSERT_EQUAL(
        static_cast<int>(AudibleState::Muted),
        static_cast<int>(controller.snapshot().audible)
    );

    controller.tick(1'181, 191'000);
    TEST_ASSERT_EQUAL(
        static_cast<int>(AudibleState::Sounding),
        static_cast<int>(controller.snapshot().audible)
    );
}

void test_muted_siren_can_be_rearmed_immediately() {
    HazardSirenController controller;
    controller.setRisk(RiskLevel::Normal, 1'000, 10'000);
    controller.mute(1800, 1'000, 10'000);
    TEST_ASSERT_EQUAL(
        static_cast<int>(SirenCommandResult::Applied),
        static_cast<int>(controller.resume(1'001, 11'000))
    );
    TEST_ASSERT_EQUAL(
        static_cast<int>(AudibleState::Silent),
        static_cast<int>(controller.snapshot().audible)
    );
    TEST_ASSERT_EQUAL_UINT64(0, controller.snapshot().muteUntilEpochSeconds);

    controller.setRisk(RiskLevel::Alarm, 1'002, 12'000);
    controller.mute(1800, 1'002, 12'000);
    controller.resume(1'003, 13'000);
    TEST_ASSERT_EQUAL(
        static_cast<int>(AudibleState::Sounding),
        static_cast<int>(controller.snapshot().audible)
    );
    TEST_ASSERT_EQUAL_UINT64(0, controller.snapshot().muteUntilEpochSeconds);
}

void test_siren_test_is_bounded_and_disallowed_during_hazard() {
    HazardSirenController controller;
    controller.setRisk(RiskLevel::Normal, 1'000, 10'000);
    TEST_ASSERT_EQUAL(
        static_cast<int>(SirenCommandResult::Applied),
        static_cast<int>(controller.startTest(5, 10'000))
    );
    controller.tick(1'006, 15'001);
    TEST_ASSERT_EQUAL(
        static_cast<int>(AudibleState::Silent),
        static_cast<int>(controller.snapshot().audible)
    );

    controller.setRisk(RiskLevel::Emergency, 1'006, 16'000);
    TEST_ASSERT_EQUAL(
        static_cast<int>(SirenCommandResult::ActiveHazard),
        static_cast<int>(controller.startTest(5, 16'000))
    );
}

void test_restore_never_extends_an_expired_mute() {
    HazardSirenController controller;
    controller.setRisk(RiskLevel::Alarm, 1'000, 10'000);
    controller.restoreMute(999, 1'000, 10'000);
    TEST_ASSERT_EQUAL(
        static_cast<int>(AudibleState::Sounding),
        static_cast<int>(controller.snapshot().audible)
    );
    TEST_ASSERT_EQUAL_UINT64(0, controller.snapshot().muteUntilEpochSeconds);
}

// --- Risk rules (hazard_risk.h; same values as the Simulator) -------------

namespace {

HazardInputs healthy(float gas = 0.0F, float temperature = 28.0F, float humidity = 60.0F) {
    HazardInputs inputs;
    inputs.mq2 = Mq2State::Ready;
    inputs.gasPercentLel = gas;
    inputs.dhtHealthy = true;
    inputs.temperatureC = temperature;
    inputs.humidityPercent = humidity;
    return inputs;
}

int risk(HazardRiskEvaluator& evaluator, const HazardInputs& inputs, std::uint64_t now) {
    return static_cast<int>(evaluator.update(inputs, now));
}

constexpr int NORMAL = static_cast<int>(RiskLevel::Normal);
constexpr int WARNING = static_cast<int>(RiskLevel::Warning);
constexpr int ALARM = static_cast<int>(RiskLevel::Alarm);
constexpr int EMERGENCY = static_cast<int>(RiskLevel::Emergency);
constexpr int SENSOR_FAULT = static_cast<int>(RiskLevel::SensorFault);

}  // namespace

void test_gas_bands_use_percent_lel_with_two_points_of_hysteresis() {
    HazardRiskEvaluator evaluator;
    TEST_ASSERT_EQUAL(NORMAL, risk(evaluator, healthy(9.9F), 0));
    TEST_ASSERT_EQUAL(WARNING, risk(evaluator, healthy(10.0F), 2'000));
    TEST_ASSERT_EQUAL(WARNING, risk(evaluator, healthy(8.0F), 4'000));
    TEST_ASSERT_EQUAL(NORMAL, risk(evaluator, healthy(7.9F), 6'000));
    TEST_ASSERT_EQUAL(ALARM, risk(evaluator, healthy(20.0F), 8'000));
    TEST_ASSERT_EQUAL(ALARM, risk(evaluator, healthy(18.0F), 10'000));
    TEST_ASSERT_EQUAL(WARNING, risk(evaluator, healthy(17.9F), 12'000));
    TEST_ASSERT_EQUAL(1, evaluator.gasBand());
}

void test_flame_and_gas_alarm_outrank_a_sensor_fault() {
    HazardRiskEvaluator evaluator;
    HazardInputs inputs = healthy(25.0F);
    inputs.dhtHealthy = false;
    TEST_ASSERT_EQUAL(ALARM, risk(evaluator, inputs, 0));
    inputs.flameDetected = true;
    TEST_ASSERT_EQUAL(EMERGENCY, risk(evaluator, inputs, 2'000));
    inputs.flameDetected = false;
    inputs.gasPercentLel = 1.0F;
    TEST_ASSERT_EQUAL(SENSOR_FAULT, risk(evaluator, inputs, 4'000));
}

void test_a_warming_mq2_is_never_normal_and_its_reading_is_ignored() {
    HazardRiskEvaluator evaluator;
    HazardInputs inputs = healthy(45.0F);
    inputs.mq2 = Mq2State::WarmingUp;
    TEST_ASSERT_EQUAL(SENSOR_FAULT, risk(evaluator, inputs, 0));
    TEST_ASSERT_EQUAL(0, evaluator.gasBand());
    inputs.mq2 = Mq2State::Ready;
    TEST_ASSERT_EQUAL(ALARM, risk(evaluator, inputs, 30'000));
    inputs.mq2 = Mq2State::Fault;
    inputs.gasPercentLel = 0.0F;
    TEST_ASSERT_EQUAL(ALARM, risk(evaluator, inputs, 32'000));
}

void test_heat_warns_at_43_and_clears_below_42() {
    HazardRiskEvaluator evaluator;
    TEST_ASSERT_EQUAL(NORMAL, risk(evaluator, healthy(0.0F, 42.0F), 0));
    TEST_ASSERT_EQUAL(WARNING, risk(evaluator, healthy(0.0F, 43.0F), 120'000));
    TEST_ASSERT_EQUAL(WARNING, risk(evaluator, healthy(0.0F, 42.0F), 240'000));
    TEST_ASSERT_EQUAL(NORMAL, risk(evaluator, healthy(0.0F, 41.0F), 360'000));
}

void test_a_rise_of_8_degrees_within_a_minute_warns() {
    HazardRiskEvaluator evaluator;
    TEST_ASSERT_EQUAL(NORMAL, risk(evaluator, healthy(0.0F, 28.0F), 0));
    TEST_ASSERT_EQUAL(NORMAL, risk(evaluator, healthy(0.0F, 32.0F), 30'000));
    TEST_ASSERT_EQUAL(WARNING, risk(evaluator, healthy(0.0F, 36.0F), 60'000));
    TEST_ASSERT_TRUE(evaluator.heatRise());

    HazardRiskEvaluator slow;
    for (std::uint64_t second = 0; second <= 240; second += 2) {
        const float temperature = 28.0F + static_cast<float>(second) / 30.0F;  // 2 C per minute
        TEST_ASSERT_EQUAL(NORMAL, risk(slow, healthy(0.0F, temperature), second * 1'000));
    }
}

void test_humidity_at_the_dht11_ceiling_for_ten_minutes_warns() {
    HazardRiskEvaluator evaluator;
    TEST_ASSERT_EQUAL(NORMAL, risk(evaluator, healthy(0.0F, 28.0F, 90.0F), 0));
    TEST_ASSERT_EQUAL(NORMAL, risk(evaluator, healthy(0.0F, 28.0F, 90.0F), 599'000));
    TEST_ASSERT_EQUAL(WARNING, risk(evaluator, healthy(0.0F, 28.0F, 90.0F), 600'000));
    TEST_ASSERT_EQUAL(NORMAL, risk(evaluator, healthy(0.0F, 28.0F, 89.0F), 602'000));
    TEST_ASSERT_EQUAL(NORMAL, risk(evaluator, healthy(0.0F, 28.0F, 90.0F), 604'000));
}

// --- MQ-2 in % LEL (mq2_sensor.h) ----------------------------------------

void test_mq2_reads_percent_lel_from_the_datasheet_curve() {
    // AO for Rs/RL = 10 on a 5 V module: 5000 / 11 mV.
    TEST_ASSERT_FLOAT_WITHIN(0.01F, 10.0F, mq2ResistanceRatio(5000.0F / 11.0F, 5000.0F));
    const float r0 = 10.0F / Mq2Curve::CLEAN_AIR_RATIO;
    TEST_ASSERT_TRUE(mq2PercentLel(10.0F, r0) < 0.1F);  // clean air
    // Rs/R0 for 1 900 ppm (10 % LEL) and 3 800 ppm (20 % LEL) on the LPG line.
    const auto ratioFor = [](float ppm) {
        return std::pow(10.0F, Mq2Curve::LPG_LOG10_RATIO
            + Mq2Curve::LPG_SLOPE * (std::log10(ppm) - Mq2Curve::LPG_LOG10_PPM));
    };
    TEST_ASSERT_FLOAT_WITHIN(0.05F, 10.0F, mq2PercentLel(ratioFor(1'900.0F) * r0, r0));
    TEST_ASSERT_FLOAT_WITHIN(0.1F, 20.0F, mq2PercentLel(ratioFor(3'800.0F) * r0, r0));
    // Never above the top of the datasheet range (10 000 ppm = 52.6 % LEL).
    TEST_ASSERT_FLOAT_WITHIN(0.1F, 52.6F, mq2PercentLel(mq2ResistanceRatio(5000.0F, 5000.0F), r0));
    TEST_ASSERT_TRUE(mq2ResistanceRatio(0.0F, 5000.0F) < 0.0F);
    TEST_ASSERT_TRUE(std::isnan(mq2PercentLel(1.0F, 0.0F)));
}

void test_mq2_learns_r0_from_clean_air() {
    Mq2Calibrator calibrator(3);
    TEST_ASSERT_FALSE(calibrator.add(9.0F));
    TEST_ASSERT_FALSE(calibrator.add(-1.0F));
    TEST_ASSERT_FALSE(calibrator.add(10.0F));
    TEST_ASSERT_TRUE(calibrator.add(11.0F));
    TEST_ASSERT_FLOAT_WITHIN(0.001F, 10.0F / Mq2Curve::CLEAN_AIR_RATIO, calibrator.r0());
    TEST_ASSERT_TRUE(calibrator.add(1.0F));
    TEST_ASSERT_FLOAT_WITHIN(0.001F, 10.0F / Mq2Curve::CLEAN_AIR_RATIO, calibrator.r0());
}

int main(int, char**) {
    UNITY_BEGIN();
    RUN_TEST(test_alarm_sounds_then_returns_after_bounded_mute);
    RUN_TEST(test_invalid_mute_duration_is_rejected);
    RUN_TEST(test_standby_siren_can_be_muted_before_a_hazard);
    RUN_TEST(test_muted_siren_can_be_rearmed_immediately);
    RUN_TEST(test_siren_test_is_bounded_and_disallowed_during_hazard);
    RUN_TEST(test_restore_never_extends_an_expired_mute);
    RUN_TEST(test_gas_bands_use_percent_lel_with_two_points_of_hysteresis);
    RUN_TEST(test_flame_and_gas_alarm_outrank_a_sensor_fault);
    RUN_TEST(test_a_warming_mq2_is_never_normal_and_its_reading_is_ignored);
    RUN_TEST(test_heat_warns_at_43_and_clears_below_42);
    RUN_TEST(test_a_rise_of_8_degrees_within_a_minute_warns);
    RUN_TEST(test_humidity_at_the_dht11_ceiling_for_ten_minutes_warns);
    RUN_TEST(test_mq2_reads_percent_lel_from_the_datasheet_curve);
    RUN_TEST(test_mq2_learns_r0_from_clean_air);
    return UNITY_END();
}
