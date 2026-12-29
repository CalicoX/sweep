// Bake a small, repeatable monochrome tile for both Qt Quick renderers.
// Combine two uniform samples to concentrate the grain near graphite gray.
const { writeFileSync } = require('node:fs');
const size = 256;
const pixels = Buffer.alloc(size * size);
let seed = 123456789;
for (let i = 0; i < pixels.length; ++i) {
  seed ^= seed << 13;
  seed ^= seed >>> 17;
  seed ^= seed << 5;
  pixels[i] = ((seed >>> 24) + ((seed >>> 16) & 255)) >> 3;
}
writeFileSync(process.argv[2], Buffer.concat([
  Buffer.from(`P5\n${size} ${size}\n255\n`), pixels
]));
