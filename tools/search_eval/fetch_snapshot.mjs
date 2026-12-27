import fs from 'node:fs';
import path from 'node:path';

const UA = 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36';
const CONTEXT = {
  client: {
    clientName: 'WEB_REMIX',
    clientVersion: '1.20260707.12.00',
    hl: 'en',
    gl: 'US',
  },
};

const PARAMS = {
  unfiltered: null,
  songs: 'EgWKAQIIAWoMEAMQBBAJEAoQBRAV',
  videos: 'EgWKAQIQAWoMEAMQBBAJEAoQBRAV',
  albums: 'EgWKAQIYAWoMEAMQBBAJEAoQBRAV',
  artists: 'EgWKAQIgAWoMEAMQBBAJEAoQBRAV',
  playlists: 'EgWKAQIoAWoMEAMQBBAJEAoQBRAV',
};

async function postInnerTube(endpoint, body) {
  const res = await fetch(`https://music.youtube.com/youtubei/v1/${endpoint}?prettyPrint=false`, {
    method: 'POST',
    headers: {
      'Content-Type': 'application/json',
      'User-Agent': UA,
      'Origin': 'https://music.youtube.com',
      'Referer': 'https://music.youtube.com/',
    },
    body: JSON.stringify({ context: CONTEXT, ...body }),
  });
  if (!res.ok) return null;
  return res.json();
}

async function fetchQueryBundle(query) {
  const entries = await Promise.all([
    postInnerTube('search', { query }),
    postInnerTube('search', { query, params: PARAMS.songs }),
    postInnerTube('search', { query, params: PARAMS.videos }),
    postInnerTube('search', { query, params: PARAMS.albums }),
    postInnerTube('search', { query, params: PARAMS.artists }),
    postInnerTube('search', { query, params: PARAMS.playlists }),
    postInnerTube('music/get_search_suggestions', { input: query }),
  ]);
  return {
    query,
    unfiltered: entries[0],
    songs: entries[1],
    videos: entries[2],
    albums: entries[3],
    artists: entries[4],
    playlists: entries[5],
    suggestions: entries[6],
  };
}

const dir = path.dirname(new URL(import.meta.url).pathname.replace(/^\/([A-Za-z]:)/, '$1'));
const golden = JSON.parse(fs.readFileSync(path.join(dir, 'golden_set.json'), 'utf8'));
const heldout = JSON.parse(fs.readFileSync(path.join(dir, 'heldout_set.json'), 'utf8'));

const allQueries = [...new Set([...golden, ...heldout].map((x) => x.query))];
console.log(`Fetching live InnerTube data for ${allQueries.length} unique queries...`);

const snapshot = {};
for (let i = 0; i < allQueries.length; i += 4) {
  const batch = allQueries.slice(i, i + 4);
  const bundles = await Promise.all(batch.map(fetchQueryBundle));
  for (const b of bundles) {
    snapshot[b.query] = b;
  }
  console.log(`  [${Math.min(i + 4, allQueries.length)}/${allQueries.length}] fetched`);
}

fs.mkdirSync(path.join(dir, 'fixtures'), { recursive: true });
const outPath = path.join(dir, 'fixtures', 'live_snapshot.json');
fs.writeFileSync(outPath, JSON.stringify(snapshot));
console.log(`Saved ${outPath} (${(fs.statSync(outPath).size / 1024 / 1024).toFixed(2)} MB)`);
