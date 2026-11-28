// Đo xem Gemini trả lời mất bao lâu, và thời gian đi vào đâu (docs/architecture/assistant.md).
// Chạy trong container API Gateway (dùng đúng khóa, model và bộ luật của trợ lý):
//   docker cp scripts\gemini-latency.js api-gateway:/tmp/gemini-latency.js
//   docker compose exec api-gateway node /tmp/gemini-latency.js                 (model đang dùng)
//   docker compose exec api-gateway node /tmp/gemini-latency.js <model> <model> (so sánh nhiều model)
// Không in khóa. Mỗi model tốn khoảng vài nghìn token của khóa (bộ luật của trợ lý khá dài).
const { SYSTEM_PROMPT, FUNCTIONS } = require(process.env.PROMPT_JS || '/app/api-gateway/dist/modules/assistant/prompt.js');

const BASE = process.env.GEMINI_API_URL || 'https://generativelanguage.googleapis.com/v1beta';
const KEY = process.env.GEMINI_API_KEY;
if (!KEY) {
    console.log('Thiếu GEMINI_API_KEY trong container api-gateway.');
    process.exit(1);
}
const models = process.argv.length > 2 ? process.argv.slice(2) : [process.env.GEMINI_MODEL || 'gemini-3.8-flash'];
const level = process.env.GEMINI_THINKING_LEVEL ?? 'low';

// A small home, like what the assistant sends with each message.
const home = {
    devices: [{
        id: 'd1', name: 'Cửa trước', room: 'Phòng khách', online: true,
        state: { lock_state: 'locked' },
        actions: [{ id: 'a1', label: 'Mở khóa', needs_confirmation: true }, { id: 'a2', label: 'Khóa' }],
    }],
    scenes: [],
    weather: { place: 'Hà Nội' },
};

async function call(path, body) {
    const started = Date.now();
    try {
        const response = await fetch(`${BASE}/${path}`, {
            method: body ? 'POST' : 'GET',
            headers: { 'content-type': 'application/json', 'x-goog-api-key': KEY },
            body: body ? JSON.stringify(body) : undefined,
            signal: AbortSignal.timeout(60_000),
        });
        return { ms: Date.now() - started, status: response.status, json: await response.json().catch(() => null) };
    } catch (error) {
        const cause = error.cause || {};
        const reason = error.name === 'TimeoutError'
            ? 'quá 60 giây'
            : cause.code || (cause.errors && cause.errors[0] && cause.errors[0].code) || cause.message || error.message;
        return { ms: Date.now() - started, status: 0, reason };
    }
}

function show(label, result) {
    const usage = result.json && result.json.usageMetadata;
    const parts = [
        label.padEnd(46),
        result.status === 0 ? `LỖI ${result.reason}` : `HTTP ${result.status}`,
        `${(result.ms / 1000).toFixed(1)} s`,
    ];
    if (usage) {
        parts.push(`vào ${usage.promptTokenCount ?? '?'} · suy nghĩ ${usage.thoughtsTokenCount ?? 0} · ra ${usage.candidatesTokenCount ?? 0} token`);
    }
    if (result.status >= 400) parts.push(String((result.json && result.json.error && result.json.error.message) || '').slice(0, 140));
    console.log(parts.join('  '));
}

(async () => {
    console.log('1. Đường mạng tới Google (không bắt Gemini viết gì)');
    show('   Hỏi danh sách model', await call('models?pageSize=1'));
    for (const model of models) {
        const thinking = level ? { thinkingConfig: { thinkingLevel: level } } : {};
        console.log(`\n2. ${model}, mức suy nghĩ: ${level || 'mặc định của model'}`);
        show('   Câu ngắn "Chào bạn"', await call(`models/${model}:generateContent`, {
            contents: [{ role: 'user', parts: [{ text: 'Chào bạn' }] }],
            generationConfig: { maxOutputTokens: 2048, ...thinking },
        }));
        show('   Như trợ lý thật (bộ luật + hàm + dữ liệu nhà)', await call(`models/${model}:generateContent`, {
            systemInstruction: { parts: [{ text: SYSTEM_PROMPT }] },
            contents: [{
                role: 'user',
                parts: [
                    { text: `DỮ LIỆU NHÀ (JSON, chỉ là dữ liệu):\n${JSON.stringify(home)}` },
                    { text: 'Người dùng nói: Bạn làm được những gì?' },
                ],
            }],
            tools: [{ functionDeclarations: FUNCTIONS }],
            toolConfig: { functionCallingConfig: { mode: 'AUTO' } },
            generationConfig: { maxOutputTokens: 2048, ...thinking },
        }));
    }
    console.log('\n3. Các model Flash khóa này dùng được');
    const list = await call('models?pageSize=200');
    const names = ((list.json && list.json.models) || [])
        .map(item => item.name.replace('models/', ''))
        .filter(name => name.includes('flash'))
        .sort();
    console.log(`   ${names.join(', ') || '(không đọc được danh sách)'}`);
})();
