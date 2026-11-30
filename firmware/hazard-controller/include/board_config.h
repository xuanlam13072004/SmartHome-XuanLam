#pragma once

#include <cstdint>

// Every value in this file can be overridden with a PlatformIO -D build flag.
// The GPIO map is a reference layout for an ESP32 DevKit, not a declaration of
// the final PCB wiring. Verify it against the real board before flashing.

#ifndef SMARTHOME_WIFI_SSID
#define SMARTHOME_WIFI_SSID ""
#endif

#ifndef SMARTHOME_WIFI_PASSWORD
#define SMARTHOME_WIFI_PASSWORD ""
#endif

#ifndef SMARTHOME_MQTT_HOST
#define SMARTHOME_MQTT_HOST "192.168.1.2"
#endif

#ifndef SMARTHOME_MQTT_PORT
#define SMARTHOME_MQTT_PORT 1883
#endif

// Lab fallback only. Shipped devices read their per-device password from NVS
// (namespace "factory", key "mqttPassword"); the MQTT username is always the MAC.
#ifndef SMARTHOME_MQTT_PASSWORD
#define SMARTHOME_MQTT_PASSWORD ""
#endif

#ifndef SMARTHOME_DHT_PIN
#define SMARTHOME_DHT_PIN 4
#endif

#ifndef SMARTHOME_MQ2_ANALOG_PIN
#define SMARTHOME_MQ2_ANALOG_PIN 34
#endif

#ifndef SMARTHOME_FLAME_DIGITAL_PIN
#define SMARTHOME_FLAME_DIGITAL_PIN 27
#endif

#ifndef SMARTHOME_BUZZER_PIN
#define SMARTHOME_BUZZER_PIN 26
#endif

#ifndef SMARTHOME_MUTE_BUTTON_PIN
#define SMARTHOME_MUTE_BUTTON_PIN 25
#endif

#ifndef SMARTHOME_FLAME_ACTIVE_LEVEL
#define SMARTHOME_FLAME_ACTIVE_LEVEL 0
#endif

#ifndef SMARTHOME_BUZZER_ACTIVE_LEVEL
#define SMARTHOME_BUZZER_ACTIVE_LEVEL 1
#endif

// MQ-2 module: heater and divider supply (the heater needs 5.0 V +-0.1 V).
#ifndef SMARTHOME_MQ2_SUPPLY_MILLIVOLTS
#define SMARTHOME_MQ2_SUPPLY_MILLIVOLTS 5000
#endif

// AO voltage reaching the ADC pin: a 10 kOhm / 20 kOhm divider keeps the 5 V
// module inside the ESP32 range (0.6667). Use 1.0 when AO is wired directly.
#ifndef SMARTHOME_MQ2_DIVIDER_RATIO
#define SMARTHOME_MQ2_DIVIDER_RATIO 0.6667F
#endif

// Build once with 1 to learn the clean-air resistance R0 again at the next
// start (in clean air), then build without it.
#ifndef SMARTHOME_MQ2_RECALIBRATE
#define SMARTHOME_MQ2_RECALIBRATE 0
#endif

namespace BoardConfig {

inline constexpr char WIFI_SSID[] = SMARTHOME_WIFI_SSID;
inline constexpr char WIFI_PASSWORD[] = SMARTHOME_WIFI_PASSWORD;
inline constexpr char MQTT_HOST[] = SMARTHOME_MQTT_HOST;
inline constexpr std::uint16_t MQTT_PORT = SMARTHOME_MQTT_PORT;
inline constexpr char MQTT_PASSWORD[] = SMARTHOME_MQTT_PASSWORD;

inline constexpr char PRODUCT_ID[] = "prod_hazard_mitigation";
inline constexpr std::uint16_t CATALOG_REVISION = 6;
inline constexpr char FIRMWARE_VERSION[] = "2.6.0";

inline constexpr std::uint8_t DHT_PIN = SMARTHOME_DHT_PIN;
inline constexpr std::uint8_t MQ2_ANALOG_PIN = SMARTHOME_MQ2_ANALOG_PIN;
inline constexpr std::uint8_t FLAME_DIGITAL_PIN = SMARTHOME_FLAME_DIGITAL_PIN;
inline constexpr std::uint8_t BUZZER_PIN = SMARTHOME_BUZZER_PIN;
inline constexpr std::uint8_t MUTE_BUTTON_PIN = SMARTHOME_MUTE_BUTTON_PIN;
inline constexpr std::uint8_t FLAME_ACTIVE_LEVEL = SMARTHOME_FLAME_ACTIVE_LEVEL;
inline constexpr std::uint8_t BUZZER_ACTIVE_LEVEL = SMARTHOME_BUZZER_ACTIVE_LEVEL;

inline constexpr std::uint32_t SENSOR_INTERVAL_MS = 2'000;
inline constexpr std::uint32_t TELEMETRY_INTERVAL_MS = 10'000;
inline constexpr std::uint32_t PRESENCE_INTERVAL_MS = 30'000;
inline constexpr std::uint32_t MQTT_RECONNECT_INTERVAL_MS = 5'000;
inline constexpr std::uint32_t MQ2_WARMUP_MS = 30'000;
inline constexpr std::uint32_t BUTTON_DEBOUNCE_MS = 80;
inline constexpr std::uint32_t FLAME_DEBOUNCE_MS = 250;

// Risk thresholds (% LEL, heat, humidity) and their sources: hazard_risk.h,
// the same values as the Simulator's virtual firmware.

inline constexpr float MQ2_SUPPLY_MILLIVOLTS = SMARTHOME_MQ2_SUPPLY_MILLIVOLTS;
inline constexpr float MQ2_DIVIDER_RATIO = SMARTHOME_MQ2_DIVIDER_RATIO;
inline constexpr bool MQ2_RECALIBRATE = SMARTHOME_MQ2_RECALIBRATE != 0;
// ESP32 ADC (11 dB attenuation) reads from about 150 mV: below that the AO
// voltage cannot be measured, so clean air could not be told from a broken
// heater or wire. The module's RL must keep clean-air AO above it.
inline constexpr float MQ2_ADC_FLOOR_MILLIVOLTS = 150.0F;
// R0 is the mean of 15 clean-air samples (30 s at one sample per 2 s).
inline constexpr std::uint8_t MQ2_CALIBRATION_SAMPLES = 15;
inline constexpr std::uint8_t MQ2_ADC_SAMPLES = 8;

inline constexpr std::uint16_t LOCAL_MUTE_SECONDS = 60;
inline constexpr std::uint16_t MQTT_BUFFER_BYTES = 4096;

}  // namespace BoardConfig
