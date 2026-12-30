// Run from the repository root with Node.js and sharp 0.35.6.
// The viewBox is centered so the same mark fits the different OS safe areas.
const fs = require('node:fs');
const sharp = require('sharp');
const { execFileSync } = require('node:child_process');

// The arrow is cut from the disc so adaptive and monochrome icons keep
// the same silhouette on both light and dark backgrounds.
const segment = 'M-30 -96 Q0 -106 30 -96 C27 -85 21 -80 10 -81 Q0 -82 -10 -81 C-21 -80 -27 -85 -30 -96Z';
const disc = 'M0 -62 A62 62 0 1 1 0 62 A62 62 0 1 1 0 -62Z';
const arrow = 'M-7 -36 Q0 -43 7 -36 L35 -8 Q40 -3 36 3 L31 8 Q26 13 21 8 L11 -2 V29 Q11 36 4 36 H-4 Q-11 36 -11 29 V-2 L-21 8 Q-26 13 -31 8 L-36 3 Q-40 -3 -35 -8Z';
const mark = '<path fill-rule="evenodd" d="' + disc + arrow + '"/>' + Array.from({ length: 8 }, (_, i) =>
  '<path transform="rotate(' + i * 45 + ')" d="' + segment + '"/>').join('');
const round = '<circle r="125" fill="white"/>';
const tile = '<rect x="-103" y="-103" width="206" height="206" rx="47" fill="white"/>';
const white = '<rect x="-128" y="-128" width="256" height="256" fill="white"/>';

function render(width, height, background, scale, extra = '') {
  const viewWidth = 256 * width / height;
  const svg = `<svg xmlns="http://www.w3.org/2000/svg" width="${width * 3}" height="${height * 3}"
    viewBox="${-viewWidth / 2} -128 ${viewWidth} 256">
    ${background}<g fill="#000" transform="scale(${scale})">${mark}</g>${extra}</svg>`;
  return sharp(Buffer.from(svg)).resize(width, height).png();
}

function banner() {
  return sharp(Buffer.from(`<svg xmlns="http://www.w3.org/2000/svg" width="960" height="540" viewBox="0 0 320 180">
    <rect width="320" height="180" fill="white"/>
    <g transform="translate(160 62) scale(.39)">${mark}</g>
    <text x="160" y="150" text-anchor="middle" font-family="Arial" font-size="40" font-weight="bold">localsendup</text>
  </svg>`)).resize(320, 180);
}

function badge(success) {
  return `<circle cx="86" cy="-86" r="38" fill="${success ? '#30d158' : '#ff453a'}"/>
    <path d="${success ? 'M71 -86 l11 13 21 -27' : 'M74 -98 l24 24 M98 -98 l-24 24'}"
      fill="none" stroke="white" stroke-width="6" stroke-linecap="round" stroke-linejoin="round"/>`;
}

async function png(file) {
  const { width, height } = await sharp(file).metadata();
  let icon;
  if (file.endsWith('/banner.png')) {
    icon = banner();
  } else if (file.includes('macos/')) {
    const overlay = file.includes('With') ? badge(file.includes('Success')) : '';
    icon = render(width, height, tile, .8, overlay);
  } else if (file.includes('BadgeLogo')) {
    icon = render(width, height, '', 1.25);
  } else if (file.includes('quicktile')) {
    icon = render(width, height, '', .8);
  } else if (file.includes('foreground') || file.includes('monochrome')) {
    icon = render(width, height, '', .67);
  } else if (file.includes('/ios/') || file.includes('playstore') || file.includes('maskable') || file.includes('fastlane')) {
    icon = render(width, height, white, 1).removeAlpha();
  } else if (file.includes('assets/img/') && width !== 32) {
    icon = render(width, height, '', 1);
  } else {
    icon = render(width, height, round, .94);
  }
  fs.writeFileSync(file, await icon.png().toBuffer());
}

async function ico() {
  const sizes = [256, 128, 64, 48, 32, 16];
  const images = await Promise.all(sizes.map(size => render(size, size, round, .94).toBuffer()));
  const header = Buffer.alloc(6 + sizes.length * 16);
  header.writeUInt16LE(1, 2);
  header.writeUInt16LE(sizes.length, 4);
  let offset = header.length;
  sizes.forEach((size, i) => {
    const pos = 6 + i * 16;
    header[pos] = header[pos + 1] = size % 256;
    header.writeUInt16LE(1, pos + 4);
    header.writeUInt16LE(32, pos + 6);
    header.writeUInt32LE(images[i].length, pos + 8);
    header.writeUInt32LE(offset, pos + 12);
    offset += images[i].length;
  });
  return Buffer.concat([header, ...images]);
}

function chunk(id, data) {
  const header = Buffer.alloc(8);
  header.write(id);
  header.writeUInt32BE(data.length + 8, 4);
  return Buffer.concat([header, data]);
}

async function main() {
  const targets = [
    'app/android/app/src/main/*ic_launcher*.png',
    'app/android/app/src/main/res/drawable/banner.png',
    ...[32, 128, 256, 512].map(size => `app/assets/img/logo-${size}.png`),
    'app/ios/Runner/Assets.xcassets/AppIcon.appiconset/*.png',
    'app/macos/Runner/Assets.xcassets/AppIcon*/*.png',
    'app/web/favicon.png', 'app/web/icons/Icon-*.png',
    'support/build/msix/content/Images/*.png',
    'fastlane/metadata/android/*/images/icon.png',
  ];
  const files = execFileSync('git', ['ls-files', '-z', ...targets], { encoding: 'utf8' });
  for (const file of files.split('\0').filter(Boolean)) await png(file);
  fs.writeFileSync('support/download/logo.png', await render(512, 512, '', 1).toBuffer());
  const windows = await ico();
  for (const file of ['app/assets/img/logo.ico', 'app/assets/packaging/logo.ico', 'app/windows/runner/resources/app_icon.ico']) {
    fs.writeFileSync(file, windows);
  }
  const sizes = { icp4:16, icp5:32, icp6:64, ic07:128, ic08:256, ic09:512, ic10:1024, ic11:32, ic12:64, ic13:256, ic14:512 };
  const icons = Object.entries(sizes).map(([id, size]) => chunk(id, fs.readFileSync(
    `app/macos/Runner/Assets.xcassets/AppIcon.appiconset/logo-1024-mac-${size}.png`)));
  fs.writeFileSync('app/macos/ShareExtension/icon.icns', chunk('icns', Buffer.concat(icons)));
}

main().catch(error => { console.error(error); process.exitCode = 1; });
