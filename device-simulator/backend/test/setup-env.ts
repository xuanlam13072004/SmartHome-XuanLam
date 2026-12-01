// Loaded before every test file (package.json "test": --import), so
// src/config/env.ts validates without a .env file and no test can reach a
// real service: every address below is a closed local port. A value already
// set in the environment wins (CI may pass its own).
process.env.NODE_ENV ||= 'test';
process.env.ADMIN_TOKEN ||= 'test-admin-token-0123456789';
process.env.CREDENTIAL_ENCRYPTION_KEY ||= '0123456789abcdef'.repeat(4);
process.env.API_GATEWAY_URL ||= 'http://127.0.0.1:1';
process.env.FACTORY_API_KEY ||= 'test-factory-key-0123456789abcdef';
process.env.MONGODB_URI ||= 'mongodb://127.0.0.1:1/simulator-test';
process.env.MQTT_HOST ||= '127.0.0.1';
