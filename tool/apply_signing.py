"""Sign release builds with the permanent key when android/key.properties exists
(written by the workflow from the KEYSTORE_B64 / KEYSTORE_PASSWORD secrets)."""
import os, re, sys

gradle = 'android/app/build.gradle.kts'
if not os.path.exists('android/key.properties'):
    print('signing: no key.properties, keeping debug signing')
    sys.exit(0)
s = open(gradle).read()
if 'signingConfigs {' not in s:
    block = '''    signingConfigs {
        create("release") {
            val p = java.util.Properties().apply { load(rootProject.file("key.properties").inputStream()) }
            storeFile = rootProject.file(p.getProperty("storeFile"))
            storePassword = p.getProperty("storePassword")
            keyAlias = p.getProperty("keyAlias")
            keyPassword = p.getProperty("keyPassword")
        }
    }

'''
    s = re.sub(r'(\n\s*buildTypes\s*\{)', '\n' + block.rstrip('\n') + r'\1', s, count=1)
s = s.replace('signingConfig = signingConfigs.getByName("debug")', 'signingConfig = signingConfigs.getByName("release")')
open(gradle, 'w').write(s)
print('signing: release key applied', 'getByName("release")' in s)
