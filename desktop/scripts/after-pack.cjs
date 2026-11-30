// macOS: geçerli Developer ID yok. electron-builder imzayı atladığında .app bundle imzası
// bozuk kalır ve indirilen uygulama Apple Silicon'da "hasar görmüş" diye açılmaz.
// Bu yüzden tüm bundle'ı ad-hoc imzalıyoruz (codesign xattr'lı dosyaları reddeder, önce temizlenir).
const path = require('node:path')
const { execFileSync } = require('node:child_process')

exports.default = async function afterPack(context) {
  if (context.electronPlatformName !== 'darwin') {
    return
  }

  const appPath = path.join(context.appOutDir, `${context.packager.appInfo.productFilename}.app`)

  execFileSync('xattr', ['-cr', appPath])
  execFileSync('codesign', ['--force', '--deep', '--sign', '-', appPath], { stdio: 'inherit' })
}
