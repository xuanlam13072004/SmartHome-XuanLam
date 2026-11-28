import './setup-env';
import test from 'node:test';
import assert from 'node:assert/strict';
import Fastify from 'fastify';
import errorHandlerPlugin from '../src/plugins/errorHandler';
import { httpError } from '../src/utils/httpError';

/** What a client sees of a server-side failure. */
test('a deliberate 503 keeps its message; any other 5xx is hidden', async (t) => {
    const app = Fastify({ logger: false });
    await app.register(errorHandlerPlugin);
    app.get('/off', async () => { throw httpError(503, 'ASSISTANT_UNAVAILABLE', 'Trợ lý đang tạm dừng, hãy thử lại sau.'); });
    app.get('/bug', async () => { throw new Error('column "x" does not exist'); });
    app.get('/db', async () => { throw Object.assign(new Error('terminating connection'), { code: '57P01' }); });
    app.get('/plan', async () => { throw httpError(500, 'ASSISTANT_PLAN_MISSING', 'The free plan is missing'); });
    t.after(() => app.close());

    const off = await app.inject({ url: '/off' });
    assert.equal(off.statusCode, 503);
    assert.deepEqual(off.json().error, { code: 'ASSISTANT_UNAVAILABLE', message: 'Trợ lý đang tạm dừng, hãy thử lại sau.' });

    for (const url of ['/bug', '/db', '/plan']) {
        const hidden = await app.inject({ url });
        assert.equal(hidden.statusCode, 500, url);
        assert.deepEqual(hidden.json().error, { code: 'INTERNAL_ERROR', message: 'Internal server error' }, url);
    }
});
