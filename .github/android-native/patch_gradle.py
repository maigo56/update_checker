#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
为 Flutter 生成的 Android 工程注入构建配置：
- release 签名（若 android/key.properties 存在）
- core library desugaring（flutter_local_notifications 必需）

由 .github/workflows/build-android.yml 在 build 前调用：
    python3 .github/android-native/patch_gradle.py

幂等：重复执行不会重复注入。
"""

import re
import sys
from pathlib import Path

GRADLE_KTS = Path("android/app/build.gradle.kts")
GRADLE_GROOVY = Path("android/app/build.gradle")
ROOT_GRADLE_KTS = Path("android/build.gradle.kts")
ROOT_GRADLE_GROOVY = Path("android/build.gradle")
KEY_PROPS = Path("android/key.properties")

SIGNING_BLOCK_KTS = '''
    signingConfigs {
        create("release") {
            val propsFile = rootProject.file("key.properties")
            if (propsFile.exists()) {
                val props = mutableMapOf<String, String>()
                propsFile.readLines().forEach { line ->
                    val idx = line.indexOf('=')
                    if (idx > 0) {
                        props[line.substring(0, idx).trim()] = line.substring(idx + 1).trim()
                    }
                }
                storeFile = file(props["storeFile"] ?: "upload-keystore.jks")
                storePassword = props["storePassword"]
                keyAlias = props["keyAlias"]
                keyPassword = props["keyPassword"]
            }
        }
    }
'''

SIGNING_BLOCK_GROOVY = '''
    signingConfigs {
        release {
            def propsFile = rootProject.file('key.properties')
            if (propsFile.exists()) {
                def props = new Properties()
                props.load(new FileInputStream(propsFile))
                storeFile file(props['storeFile'])
                storePassword props['storePassword']
                keyAlias props['keyAlias']
                keyPassword props['keyPassword']
            }
        }
    }
'''

FORCE_COMPILE_SDK_KTS = '''
// force_compile_sdk_36
subprojects {
    plugins.withId("com.android.base") {
        val androidExt = extensions.findByName("android") ?: return@withId
        val intType = Int::class.javaPrimitiveType
        val setters = listOf("compileSdkVersion", "setCompileSdk", "setCompileSdkVersion")
        for (name in setters) {
            val m = androidExt.javaClass.methods.firstOrNull {
                it.name == name &&
                    it.parameterTypes.size == 1 &&
                    it.parameterTypes[0] == intType
            }
            if (m != null) {
                try {
                    m.invoke(androidExt, 36)
                    return@withId
                } catch (_: Throwable) {}
            }
        }
    }
}
'''

FORCE_COMPILE_SDK_GROOVY = '''
// force_compile_sdk_36
subprojects { proj ->
    proj.plugins.withId('com.android.base') {
        def ext = proj.extensions.findByName('android')
        if (ext != null) {
            try {
                ext.compileSdkVersion(36)
            } catch (Throwable t) {
                try { ext.compileSdkVersion = 36 } catch (Throwable t2) {}
            }
        }
    }
}
'''

DESUGARING_DEP = 'coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4")'
DESUGARING_DEP_GROOVY = "coreLibraryDesugaring 'com.android.tools:desugar_jdk_libs:2.1.4'"


def fail(msg: str) -> None:
    print(f"ERROR: {msg}", file=sys.stderr)
    sys.exit(1)


def _insert_after_android_open(text: str, block: str) -> str:
    m = re.search(r"android\s*\{", text)
    if not m:
        fail("android { block not found in gradle file")
    return text[:m.end()] + block + text[m.end():]


def _has_release_signing(text: str) -> bool:
    return bool(
        re.search(r'signingConfigs\s*\{[\s\S]*?create\(\s*"release"\s*\)', text)
    ) or bool(re.search(r"signingConfigs\s*\{[\s\S]*?release\s*\{", text))


def patch_kts() -> None:
    text = GRADLE_KTS.read_text(encoding="utf-8")

    # 1. signing config
    if not _has_release_signing(text):
        text = _insert_after_android_open(text, SIGNING_BLOCK_KTS)
        print("Injected signingConfigs.release.")
    else:
        print("signingConfigs.release already present; skip.")

    # 2. 若 keystore 存在，把 buildTypes.release 的 signingConfig 指向 release
    if KEY_PROPS.exists():
        new_text, n = re.subn(
            r'signingConfig\s*=\s*signingConfigs\.getByName\(\s*"debug"\s*\)',
            'signingConfig = signingConfigs.getByName("release")',
            text,
        )
        if n > 0:
            text = new_text
            print(f"Switched buildTypes.release to release signing ({n}).")
        elif 'signingConfigs.getByName("release")' not in text:
            print(
                'WARNING: could not find signingConfig = signingConfigs.getByName("debug").',
                file=sys.stderr,
            )

    # 3. core library desugaring
    if "coreLibraryDesugaring" not in text:
        if re.search(r"compileOptions\s*\{", text):
            text = re.sub(
                r"(compileOptions\s*\{)",
                r"\1\n        isCoreLibraryDesugaringEnabled = true",
                text,
                count=1,
            )
        else:
            text = _insert_after_android_open(
                text,
                "\n    compileOptions {\n        isCoreLibraryDesugaringEnabled = true\n    }\n",
            )
        if re.search(r"dependencies\s*\{", text):
            text = re.sub(
                r"(dependencies\s*\{)",
                r"\1\n    " + DESUGARING_DEP,
                text,
                count=1,
            )
        else:
            text = text.rstrip() + "\n\ndependencies {\n    " + DESUGARING_DEP + "\n}\n"
        print("Enabled core library desugaring.")
    else:
        print("coreLibraryDesugaring already present; skip.")

    GRADLE_KTS.write_text(text, encoding="utf-8")
    print(f"Patched {GRADLE_KTS}")


def patch_groovy() -> None:
    text = GRADLE_GROOVY.read_text(encoding="utf-8")

    if not _has_release_signing(text):
        text = _insert_after_android_open(text, SIGNING_BLOCK_GROOVY)
        print("Injected signingConfigs.release.")
    else:
        print("signingConfigs.release already present; skip.")

    if KEY_PROPS.exists():
        new_text = text.replace(
            "signingConfig signingConfigs.debug",
            "signingConfig signingConfigs.release",
        )
        if new_text != text:
            text = new_text
            print("Groovy: switched to release signing.")
        else:
            print(
                "WARNING: could not find 'signingConfig signingConfigs.debug'.",
                file=sys.stderr,
            )

    if "coreLibraryDesugaring" not in text:
        if re.search(r"compileOptions\s*\{", text):
            text = re.sub(
                r"(compileOptions\s*\{)",
                r"\1\n        coreLibraryDesugaringEnabled true",
                text,
                count=1,
            )
        else:
            text = _insert_after_android_open(
                text,
                "\n    compileOptions {\n        coreLibraryDesugaringEnabled true\n    }\n",
            )
        if re.search(r"dependencies\s*\{", text):
            text = re.sub(
                r"(dependencies\s*\{)",
                r"\1\n    " + DESUGARING_DEP_GROOVY,
                text,
                count=1,
            )
        else:
            text = text.rstrip() + "\n\ndependencies {\n    " + DESUGARING_DEP_GROOVY + "\n}\n"
        print("Enabled core library desugaring.")
    else:
        print("coreLibraryDesugaring already present; skip.")

    GRADLE_GROOVY.write_text(text, encoding="utf-8")
    print(f"Patched {GRADLE_GROOVY}")


def force_compile_sdk() -> None:
    target = None
    snippet = None
    marker = "// force_compile_sdk_36"
    if ROOT_GRADLE_KTS.exists():
        target = ROOT_GRADLE_KTS
        snippet = FORCE_COMPILE_SDK_KTS
    elif ROOT_GRADLE_GROOVY.exists():
        target = ROOT_GRADLE_GROOVY
        snippet = FORCE_COMPILE_SDK_GROOVY
    if target is None:
        print(
            "WARNING: root gradle file not found; skip force_compile_sdk.",
            file=sys.stderr,
        )
        return
    text = target.read_text(encoding="utf-8")
    if marker in text:
        print("force_compile_sdk already applied; skip.")
        return
    text = text.rstrip() + "\n\n" + snippet + "\n"
    target.write_text(text, encoding="utf-8")
    print(
        f"Patched {target} to force compileSdk 36 for all subprojects."
    )


def main() -> None:
    if GRADLE_KTS.exists():
        patch_kts()
    elif GRADLE_GROOVY.exists():
        patch_groovy()
    else:
        fail(
            "neither android/app/build.gradle.kts nor android/app/build.gradle found"
        )
    force_compile_sdk()
    print("Done.")


if __name__ == "__main__":
    main()
