const test = require('node:test');
const assert = require('node:assert/strict');

test('API test endpoint responds', async () => {
  process.env.JWT_SECRET = process.env.JWT_SECRET || 'test-secret';
  process.env.MONGODB_URI = process.env.MONGODB_URI || '';
  const app = require('../server');
  const server = app.listen(0);
  await new Promise((resolve) => server.once('listening', resolve));
  const port = server.address().port;
  try {
    const response = await fetch(`http://127.0.0.1:${port}/api/test`);
    assert.equal(response.status, 200);
    assert.deepEqual(await response.json(), { message: 'API is working correctly' });
  } finally {
    await new Promise((resolve) => server.close(resolve));
  }
});

test('invalid JSON is rejected', async () => {
  process.env.JWT_SECRET = process.env.JWT_SECRET || 'test-secret';
  const app = require('../server');
  const server = app.listen(0);
  await new Promise((resolve) => server.once('listening', resolve));
  const port = server.address().port;
  try {
    const response = await fetch(`http://127.0.0.1:${port}/api/auth/login`, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: '{invalid',
    });
    assert.equal(response.status, 400);
  } finally {
    await new Promise((resolve) => server.close(resolve));
  }
});
