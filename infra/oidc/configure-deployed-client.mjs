function httpsOrigin(name) {
  const url = new URL(process.env[name] ?? '');
  if (url.protocol !== 'https:' || url.href !== `${url.origin}/`) {
    throw new Error(`${name} must be an HTTPS origin.`);
  }
  return url.origin;
}

const keycloak = httpsOrigin('KEYCLOAK_URL');
const clientOrigin = httpsOrigin('QUIZARENA_CLIENT_URL');
if (!process.env.KC_BOOTSTRAP_ADMIN_USERNAME || !process.env.KC_BOOTSTRAP_ADMIN_PASSWORD) {
  throw new Error('Set the Keycloak administrator credentials in the environment.');
}
const realmUrl = `${keycloak}/admin/realms/quizarena`;
const response = await fetch(`${keycloak}/realms/master/protocol/openid-connect/token`, {
  method: 'POST',
  body: new URLSearchParams({
    grant_type: 'password',
    client_id: 'admin-cli',
    username: process.env.KC_BOOTSTRAP_ADMIN_USERNAME,
    password: process.env.KC_BOOTSTRAP_ADMIN_PASSWORD,
  }),
});
if (!response.ok) throw new Error(`Keycloak admin sign-in HTTP ${response.status}`);
const headers = { authorization: `Bearer ${(await response.json()).access_token}`, 'content-type': 'application/json' };
const lookup = await fetch(`${realmUrl}/clients?clientId=quizarena-client`, { headers });
if (!lookup.ok) throw new Error(`Keycloak client lookup HTTP ${lookup.status}`);
const [client] = await lookup.json();
if (client?.clientId !== 'quizarena-client') throw new Error('QuizArena browser client was not found.');
const logout = client.attributes?.['post.logout.redirect.uris']?.split('##') ?? [];
const update = await fetch(`${realmUrl}/clients/${client.id}`, {
  method: 'PUT',
  headers,
  body: JSON.stringify({
    ...client,
    redirectUris: [...new Set([...client.redirectUris, `${clientOrigin}/auth/callback`])],
    webOrigins: [...new Set([...client.webOrigins, clientOrigin])],
    attributes: { ...client.attributes, 'post.logout.redirect.uris': [...new Set([...logout, `${clientOrigin}/`])].join('##') },
  }),
});
if (!update.ok) throw new Error(`Updating Keycloak redirect URLs returned HTTP ${update.status}`);
console.log(`Configured the QuizArena Keycloak browser client for ${clientOrigin}`);
