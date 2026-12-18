// Checks whether a PO token minted with BotGuard lifts the limit of experiment 52227522, which
// stops the streams of a visitor after about a minute. For each client, it tries a range from the
// middle of the audio with no token, with a stream token in the url, and with a player token in
// the request.
//
// Usage: npm install, then node --use-system-ca test.mjs [video id]

import { JSDOM } from 'jsdom';
import { BotGuardClient, getChallenge } from 'bgutils-js/botguard';
import { WebPoMinter } from 'bgutils-js/webpo';
import { buildURL, getHeaders } from 'bgutils-js/utils';

//-------------------------------------------------------------------------------------------------
// Settings
//-------------------------------------------------------------------------------------------------

const id = process.argv[2] || 'aqz-KE-bpKQ';

const requestKey = 'O43z0dpjhgX20SCx4KAo';

const clients = {
    VISIONOS: { clientVersion: '1.02', deviceMake: 'Apple', deviceModel: 'RealityDevice17,1',
                osName: 'visionOS', osVersion: '26.5.23O471',
                userAgent: 'Mozilla/5.0 (Macintosh; Intel Mac OS X 15_7_3) AppleWebKit/605.1.15 '
                           + '(KHTML, like Gecko) Version/26.0 Safari/605.1.15' },
    ANDROID:  { clientVersion: '21.26.364', androidSdkVersion: 30, osName: 'Android',
                osVersion: '11',
                userAgent: 'com.google.android.youtube/21.26.364 (Linux; U; Android 11) gzip' },
    IOS:      { clientVersion: '21.26.4', deviceMake: 'Apple', deviceModel: 'iPhone16,2',
                osName: 'iPhone', osVersion: '18.3.2.22D82',
                userAgent: 'com.google.ios.youtube/21.26.4 (iPhone16,2; U; CPU iOS 18_3_2 like '
                           + 'Mac OS X;)' },
    // NOTE: A web client, which these tokens are made for, to check that they work.
    MWEB:     { clientVersion: '2.20260708.05.00',
                userAgent: 'Mozilla/5.0 (iPad; CPU OS 16_7_10 like Mac OS X) AppleWebKit/605.1.15 '
                           + '(KHTML, like Gecko) Version/16.6 Mobile/15E148 Safari/604.1,gzip(gfe)' }
};

//-------------------------------------------------------------------------------------------------
// Functions
//-------------------------------------------------------------------------------------------------

async function player(name, visitor, poToken)
{
    const client = clients[name];

    const body = { context: { client: { clientName: name, hl: 'en', ...client } }, videoId: id,
                   contentCheckOk: true, racyCheckOk: true };

    if (poToken) body.serviceIntegrityDimensions = { poToken };

    const response = await fetch('https://www.youtube.com/youtubei/v1/player?prettyPrint=false', {
        method: 'POST', body: JSON.stringify(body),
        headers: { 'Content-Type': 'application/json', 'User-Agent': client.userAgent,
                   'X-Goog-Visitor-Id': visitor }
    });

    return response.json();
}

// Returns the status of 256 KB from the middle of the last audio format.
async function middle(data, name, pot)
{
    const formats = (data.streamingData?.adaptiveFormats || [])
                    .filter((format) => format.mimeType.startsWith('audio') && format.url);

    if (formats.length == 0) return (data.streamingData) ? 'no url' : data.playabilityStatus?.status;

    const format = formats[formats.length - 1];

    const start = Math.floor(format.contentLength / 2);

    const url = (pot) ? format.url + '&pot=' + pot : format.url;

    const response = await fetch(url, {
        headers: { 'User-Agent': clients[name].userAgent, Range: `bytes=${start}-${start + 262143}` }
    });

    return response.status;
}

async function minter()
{
    const { window } = new JSDOM();

    Object.assign(globalThis, { window, document: window.document });

    const challenge = await getChallenge({ requestKey, fetchFunction: fetch });

    // NOTE: The interpreter comes either as a script or as a url.
    const url = challenge.interpreterUrl?.privateDoNotAccessOrElseTrustedResourceUrlWrappedValue;

    const script = challenge.interpreterJavascript?.privateDoNotAccessOrElseSafeScriptWrappedValue
                   ?? await (await fetch('https:' + url)).text();

    new Function(script)();

    const botguard = await BotGuardClient.create({ program: challenge.program,
                                                   globalName: challenge.globalName,
                                                   globalObject: globalThis });

    const webPoSignalOutput = [];

    const snapshot = await botguard.snapshot({ webPoSignalOutput });

    const response = await fetch(buildURL('GenerateIT'), {
        method: 'POST', headers: getHeaders(), body: JSON.stringify([requestKey, snapshot])
    });

    const [integrityToken] = await response.json();

    return WebPoMinter.create({ integrityToken }, webPoSignalOutput);
}

//-------------------------------------------------------------------------------------------------
// Run
//-------------------------------------------------------------------------------------------------

// NOTE: About 4 in 10 new visitors are in the experiment.
let visitor;

for (let i = 0; i < 15 && visitor == null; i++)
{
    const data = await (await fetch('https://www.youtube.com/sw.js_data')).text();

    const value = data.match(/"(Cg[^"]+)"/)[1];

    if (JSON.stringify(await player('VISIONOS', value)).includes('52227522')) visitor = value;
}

if (visitor == null) throw new Error('No visitor in the experiment');

const mint = await minter();

const streamToken = await mint.mintAsWebsafeString(visitor);
const playerToken = await mint.mintAsWebsafeString(id);

// NOTE: For yt-dlp, to check the token with a web client.
console.log(`visitor ${visitor}\nstream token ${streamToken}`);

for (const name of Object.keys(clients))
{
    const data = await player(name, visitor);

    const result = [await middle(data, name),
                    await middle(data, name, streamToken),
                    await middle(await player(name, visitor, playerToken), name)];

    console.log(`${name}: no token ${result[0]}, stream token ${result[1]},`
                + ` player token ${result[2]}`);
}

process.exit(0);
