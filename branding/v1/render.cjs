// Run from the repository root with node branding/v1/render.cjs after installing web dependencies.
const fs = require('node:fs')
const path = require('node:path')
const assert = require('node:assert/strict')
const sharp = require(require.resolve('sharp', { paths: [path.dirname(require.resolve('next/package.json', { paths: ['./web'] }))] }))
const artwork = fs.readFileSync('branding/v1/logo-dark.svg')
const colors = ['#0B0C0F', '#6ED4E8', '#D0D4DB', '#1E2126']

async function exportIcon(file, size) {
  fs.mkdirSync(path.dirname(file), {recursive:true})
  await sharp(artwork).resize(size).removeAlpha().png().toFile(file)
  const {data,info} = await sharp(file).raw().toBuffer({resolveWithObject:true})
  assert.deepEqual([info.width,info.height,info.channels],[size,size,3])
  for (const [x,y,i] of [[0.5,0.1,0],[0.904,0.162,1],[0.1,0.05,2],[0.05,0.15,3]]) {
    const p = 3*(Math.floor(y*size)*size + Math.floor(x*size))
    assert.equal('#'+data.subarray(p,p+3).toString('hex').toUpperCase(),colors[i],file)
  }
}
async function main() {
  fs.writeFileSync('branding/v1/logo.svg', artwork)
  await exportIcon('branding/v1/logo.png', 1254)
  fs.copyFileSync('branding/v1/logo.png', 'branding/v1/logo-dark.png')
  await exportIcon('branding/v1/play-icon.png', 512)
  await exportIcon('web/app/icon.png', 128)
  const icon = 'ios/PitchDetector/Assets.xcassets/AppIcon.appiconset/AppIcon'
  await exportIcon(icon + '.png', 1024)
  fs.copyFileSync(icon + '.png', icon + '-Dark.png')
  for (const [density, size] of Object.entries({mdpi:48, hdpi:72, xhdpi:96, xxhdpi:144, xxxhdpi:192})) {
    const dir = 'android/app/src/main/res/mipmap-' + density
    await exportIcon(dir + '/ic_launcher.png', size)
    fs.copyFileSync(dir + '/ic_launcher.png', dir + '/ic_launcher_round.png')
  }
}
main().catch(e=>{console.error(e);process.exitCode=1})
