import './setup-env';
import test from 'node:test';
import assert from 'node:assert/strict';
import { env } from '../src/config/env';
import { geminiGenerate } from '../src/modules/assistant/gemini';

/** The Gemini call: a model busy at Google is replaced by the fallback model, other failures are not. */

const request = { system: 'luật', contents: [{ role: 'user' as const, parts: [{ text: 'Chào bạn' }] }], functions: [] };
const answer = { candidates: [{ content: { parts: [{ text: 'Xin chào!' }] } }], usageMetadata: { totalTokenCount: 12 } };

function setup(t: any, replies: Record<string, { status: number; body: unknown }>) {
    const saved = { key: env.GEMINI_API_KEY, model: env.GEMINI_MODEL, fallback: env.GEMINI_FALLBACK_MODEL };
    env.GEMINI_API_KEY = 'test-key';
    env.GEMINI_MODEL = 'gemini-main';
    env.GEMINI_FALLBACK_MODEL = 'gemini-spare';
    t.after(() => {
        env.GEMINI_API_KEY = saved.key;
        env.GEMINI_MODEL = saved.model;
        env.GEMINI_FALLBACK_MODEL = saved.fallback;
    });
    const asked: string[] = [];
    const warnings: string[] = [];
    t.mock.method(globalThis, 'fetch', async (url: string) => {
        const model = /models\/([^:]+):/.exec(String(url))![1];
        asked.push(model);
        const reply = replies[model];
        return new Response(JSON.stringify(reply.body), { status: reply.status, headers: { 'content-type': 'application/json' } });
    });
    const generate = geminiGenerate({ warn: (_obj, msg) => { warnings.push(msg); } });
    return { generate, asked, warnings };
}

const busy = { status: 503, body: { error: { message: 'This model is currently experiencing high demand.' } } };

test('a model busy at Google (503) is replaced by the fallback model', async (t) => {
    const { generate, asked, warnings } = setup(t, { 'gemini-main': busy, 'gemini-spare': { status: 200, body: answer } });
    const result = await generate(request);
    assert.equal(result.text, 'Xin chào!');
    assert.deepEqual(asked, ['gemini-main', 'gemini-spare']);
    assert.ok(warnings.includes('Gemini model busy; trying the fallback model'));
});

test('both busy: "Trợ lý đang tạm dừng"; quota used up: "quá tải"', async (t) => {
    const both = setup(t, { 'gemini-main': busy, 'gemini-spare': busy });
    await assert.rejects(both.generate(request), { statusCode: 503, code: 'ASSISTANT_UNAVAILABLE' });
    t.mock.restoreAll();
    const quota = setup(t, { 'gemini-main': { status: 429, body: {} }, 'gemini-spare': { status: 429, body: {} } });
    await assert.rejects(quota.generate(request), { statusCode: 503, code: 'ASSISTANT_BUSY' });
    assert.deepEqual(quota.asked, ['gemini-main', 'gemini-spare']);
});

test('a refused request (400: bad setting) does not fall back; no fallback configured = one call', async (t) => {
    const refused = setup(t, { 'gemini-main': { status: 400, body: { error: { message: 'Thinking level MINIMAL is not supported' } } } });
    await assert.rejects(refused.generate(request), { code: 'ASSISTANT_UNAVAILABLE' });
    assert.deepEqual(refused.asked, ['gemini-main']);
    t.mock.restoreAll();
    const single = setup(t, { 'gemini-main': busy });
    env.GEMINI_FALLBACK_MODEL = '';
    await assert.rejects(single.generate(request), { code: 'ASSISTANT_UNAVAILABLE' });
    assert.deepEqual(single.asked, ['gemini-main']);
});
