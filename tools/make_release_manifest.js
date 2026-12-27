#!/usr/bin/env node
const fs = require('fs');
const path = require('path');
const crypto = require('crypto');

function computeSha256(filePath) {
  const fileBuffer = fs.readFileSync(filePath);
  return crypto.createHash('sha256').update(fileBuffer).digest('hex');
}

function parseArgs() {
  const args = process.argv.slice(2);
  const options = {
    distDir: 'dist',
    version: null,
    buildNumber: 1,
    minSupportedVersion: '2.0.0',
    baseUrl: null,
    privateKey: process.env.ARGON_UPDATE_PRIVATE_KEY || null,
    privateKeyFile: null,
    outFile: 'dist/update.json',
    mandatory: false,
    notes: '• Security and performance improvements\n• Bug fixes and stability enhancements',
    notesFile: null,
    androidOnly: false,
  };

  for (let i = 0; i < args.length; i++) {
    const arg = args[i];
    if (arg === '--dist-dir' && i + 1 < args.length) options.distDir = args[++i];
    else if (arg === '--version' && i + 1 < args.length) options.version = args[++i];
    else if (arg === '--build-number' && i + 1 < args.length) options.buildNumber = parseInt(args[++i], 10);
    else if (arg === '--min-supported-version' && i + 1 < args.length) options.minSupportedVersion = args[++i];
    else if (arg === '--base-url' && i + 1 < args.length) options.baseUrl = args[++i];
    else if (arg === '--private-key' && i + 1 < args.length) options.privateKey = args[++i];
    else if (arg === '--private-key-file' && i + 1 < args.length) options.privateKeyFile = args[++i];
    else if (arg === '--out' && i + 1 < args.length) options.outFile = args[++i];
    else if (arg === '--mandatory') options.mandatory = true;
    else if (arg === '--android-only') options.androidOnly = true;
    else if (arg === '--notes' && i + 1 < args.length) options.notes = args[++i];
    else if (arg === '--notes-file' && i + 1 < args.length) options.notesFile = args[++i];
    else if (arg === '--help' || arg === '-h') {
      console.log(`
Usage: make_release_manifest [options]

Options:
  --dist-dir <dir>              Directory containing release artifacts (default: dist)
  --version <ver>               Release version (e.g. 2.13.0; default: parsed from pubspec.yaml)
  --build-number <num>          Build number (default: 1)
  --min-supported-version <ver> Minimum supported version (default: 2.0.0)
  --base-url <url>              Base URL for release downloads (default: GitHub Releases URL)
  --private-key <hex>           Ed25519 32-byte private key in hex (or env ARGON_UPDATE_PRIVATE_KEY)
  --private-key-file <file>     Path to Ed25519 private key file
  --out <file>                  Output update.json path (default: dist/update.json)
  --mandatory                   Mark this update as mandatory
  --notes <text>                Release notes text
  --notes-file <file>           Path to release notes file
      `);
      process.exit(0);
    }
  }
  return options;
}

function main() {
  const options = parseArgs();

  // 1. Resolve version
  if (!options.version) {
    const pubspecPath = path.resolve(__dirname, '../app/pubspec.yaml');
    if (fs.existsSync(pubspecPath)) {
      const pubspec = fs.readFileSync(pubspecPath, 'utf8');
      const match = pubspec.match(/version:\s*([0-9]+\.[0-9]+\.[0-9]+)(\+([0-9]+))?/);
      if (match) {
        options.version = match[1];
        if (match[3]) options.buildNumber = parseInt(match[3], 10);
      }
    }
    if (!options.version) options.version = '2.13.0';
  }

  if (!options.baseUrl) {
    options.baseUrl = `https://github.com/Divyaansh22312/ArgonMusic-releases/releases/download/v${options.version}`;
  }

  if (options.notesFile && fs.existsSync(options.notesFile)) {
    options.notes = fs.readFileSync(options.notesFile, 'utf8');
  }

  // 2. Resolve private key
  if (options.privateKeyFile && fs.existsSync(options.privateKeyFile)) {
    options.privateKey = fs.readFileSync(options.privateKeyFile, 'utf8').trim();
  }

  if (!options.privateKey) {
    console.error('Error: Ed25519 private key is required via --private-key, --private-key-file, or ARGON_UPDATE_PRIVATE_KEY env var.');
    process.exit(1);
  }

  const privHex = options.privateKey.trim().replace(/^0x/, '');
  if (privHex.length !== 64 && privHex.length !== 128) {
    console.error('Error: Ed25519 private key must be a 32-byte (64 hex characters) or 64-byte hex string.');
    process.exit(1);
  }

  // 3. Scan dist directory
  const distDir = path.resolve(options.distDir);
  if (!fs.existsSync(distDir)) {
    fs.mkdirSync(distDir, { recursive: true });
  }

  const rootFiles = fs.readdirSync(distDir);
  const androidSubdir = path.join(distDir, 'android');
  const androidFiles = fs.existsSync(androidSubdir) ? fs.readdirSync(androidSubdir) : [];
  const files = [...rootFiles, ...androidFiles];
  function findFullPath(fn) {
    if (androidFiles.includes(fn)) return path.join(androidSubdir, fn);
    return path.join(distDir, fn);
  }
  const platforms = {};

  // Check Windows artifacts (prioritizing current release version)
  if (!options.androidOnly) {
    const winInstaller = files.find(f => f.endsWith('.exe') && !f.includes('unins') && f.includes(options.version)) ||
                         files.find(f => f.endsWith('.exe') && !f.includes('unins'));
    const winPortable = files.find(f => (f.endsWith('.zip') || f.endsWith('.tar.gz')) && (f.includes('windows') || f.includes('Portable')) && f.includes(options.version)) ||
                        files.find(f => (f.endsWith('.zip') || f.endsWith('.tar.gz')) && (f.includes('windows') || f.includes('Portable')));

    if (winInstaller) {
      const fullPath = findFullPath(winInstaller);
      platforms.windows = {
        installer_url: `${options.baseUrl}/${encodeURIComponent(winInstaller)}`,
        portable_url: winPortable ? `${options.baseUrl}/${encodeURIComponent(winPortable)}` : undefined,
        size: fs.statSync(fullPath).size,
        sha256: computeSha256(fullPath),
      };
    }
  }

  // Check Android artifacts (prioritizing current release version)
  const androidUniversal = files.find(f => f.endsWith('.apk') && (f.includes('universal') || f.includes('release') || f.includes('app')) && f.includes(options.version)) ||
                           files.find(f => f.endsWith('.apk') && (f.includes('universal') || f.includes('release') || f.includes('app')));
  const androidArm64 = files.find(f => f.endsWith('.apk') && f.includes('arm64') && f.includes(options.version)) ||
                       files.find(f => f.endsWith('.apk') && f.includes('arm64'));
  const androidArmeabi = files.find(f => f.endsWith('.apk') && f.includes('armeabi') && f.includes(options.version)) ||
                         files.find(f => f.endsWith('.apk') && f.includes('armeabi'));

  if (androidUniversal || androidArm64) {
    const mainApk = androidUniversal || androidArm64;
    const fullPath = findFullPath(mainApk);
    platforms.android = {
      universal_url: `${options.baseUrl}/${encodeURIComponent(mainApk)}`,
      universal_size: fs.statSync(fullPath).size,
      universal_sha256: computeSha256(fullPath),
    };
    if (androidArm64) {
      const arm64Path = findFullPath(androidArm64);
      platforms.android.arm64_url = `${options.baseUrl}/${encodeURIComponent(androidArm64)}`;
      platforms.android.arm64_size = fs.statSync(arm64Path).size;
      platforms.android.arm64_sha256 = computeSha256(arm64Path);
    }
    const androidTv = files.find(f => f.endsWith('.apk') && f.includes('argon_tv') && f.includes(options.version)) ||
                      files.find(f => f.endsWith('.apk') && f.includes('argon_tv'));
    if (androidTv) {
      const tvPath = findFullPath(androidTv);
      platforms.android.tv_url = `${options.baseUrl}/${encodeURIComponent(androidTv)}`;
      platforms.android.tv_size = fs.statSync(tvPath).size;
      platforms.android.tv_sha256 = computeSha256(tvPath);
    }
  }

  // 4. Construct Manifest
  const manifest = {
    latest_version: options.version,
    build_number: options.buildNumber,
    min_supported_version: options.minSupportedVersion,
    published_at: new Date().toISOString(),
    release_notes: {
      en: options.notes,
      hi: options.notes,
      es: options.notes,
    },
    mandatory: options.mandatory,
    platforms: platforms,
  };

  const canonicalPayload = JSON.stringify(manifest);

  // 5. Sign with Ed25519
  const seedBuffer = Buffer.from(privHex.slice(0, 64), 'hex');
  const privKeyDer = Buffer.concat([
    Buffer.from('302e020100300506032b657004220420', 'hex'),
    seedBuffer,
  ]);
  const privKey = crypto.createPrivateKey({ key: privKeyDer, format: 'der', type: 'pkcs8' });
  const signature = crypto.sign(null, Buffer.from(canonicalPayload, 'utf8'), privKey).toString('hex');

  // Verify signature locally with derived public key
  const pubKey = crypto.createPublicKey(privKey);
  const rawPub = pubKey.export({ type: 'spki', format: 'der' }).slice(-32).toString('hex');
  const verifyOk = crypto.verify(null, Buffer.from(canonicalPayload, 'utf8'), pubKey, Buffer.from(signature, 'hex'));

  if (!verifyOk) {
    console.error('Error: Self-verification of Ed25519 signature failed!');
    process.exit(1);
  }

  // 6. Write update.json
  const fullOutput = {
    manifest: manifest,
    signature: signature,
    public_key: rawPub,
    ...manifest,
  };

  const outPath = path.resolve(options.outFile);
  fs.mkdirSync(path.dirname(outPath), { recursive: true });
  fs.writeFileSync(outPath, JSON.stringify(fullOutput, null, 2), 'utf8');

  console.log(`\n✓ Successfully generated and signed update manifest: ${outPath}`);
  console.log(`  Version:      ${options.version} (Build: ${options.buildNumber})`);
  console.log(`  Mandatory:    ${options.mandatory}`);
  console.log(`  Public Key:   ${rawPub}`);
  console.log(`  Signature:    ${signature.slice(0, 32)}...`);
  console.log(`  Platforms:    ${Object.keys(platforms).join(', ') || 'None detected in dist'}\n`);
}

main();
