#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
为 Flutter 生成的 Android 工程注入 release 签名配置。

由 .github/workflows/build-android.yml 在检测到 keystore secrets 后调用：
    python3 .github/android-native/patch_gradle.py

行为：
- 优先找 android/app/build.gradle.kts（Flutter 3.22+ 默认 Kotlin DSL）
- 找不到时退回 android/app/build.gradle（旧版 Groovy DSL）
- 在 android { 块内注入 signingConfigs.create("release") 配置（若已存在则跳过）
- 把 buildTypes.release 的 signingConfig 从 debug 改为 release
- 幂等：重复执行不会重复注入
- 失败时以非零退出码结束，让 CI 直接停住，避免产出未签名 apk
"""

import re
import sys
from pathlib import Path

GRADLE_KTS = Path("android/app/build.gradle.kts")
GRADLE_GROOVY = Path("android/app/build.gradle")

SIGNING_BLOCK_KTS = '''
    signingConfigs {
        create("release") {
            val propsFile = rootProject.file("key.properties")
            if (propsFile.exists()) {
                val props = java.util.Properties()
                props.load(java.io.FileInputStream(propsFile))
                storeFile = file(props["storeFile"] as String)
                storePassword = props["storePassword"] as String
                keyAlias = props["keyAlias"] as String
                keyPassword = props["keyPassword"] as String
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


def fail(msg: str) -> None:
    print(f"ERROR: {msg}", file=sys.stderr)
    sys.exit(1)


def inject_signing_block(text: str, block: str, has_release) -> str:
    """在 android { 块紧后注入签名配置块（若已有 release 配置则跳过）。"""
    if has_release(text):
        print("signingConfigs.release already present; skip injection.")
        return text

    m = re.search(r"android\s*\{", text)
    if not m:
        fail("android { block not found in gradle file")

    insert_at = m.end()
    patched = text[:insert_at] + block + text[insert_at:]

    # Kotlin DSL 不会自动导入 java.*，需显式 import。
    if "import java.util.Properties" not in patched:
        patched = "import java.util.Properties\nimport java.io.FileInputStream\n\n" + patched
        print("Injected Java imports for Properties / FileInputStream.")

    return patched


def patch_kts() -> None:
    text = GRADLE_KTS.read_text(encoding="utf-8")

    def has_release(t: str) -> bool:
        return bool(
            re.search(r'signingConfigs\s*\{[\s\S]*?create\(\s*"release"\s*\)', t)
        )

    text = inject_signing_block(text, SIGNING_BLOCK_KTS, has_release)

    # 把 debug 签名替换为 release
    new_text, n = re.subn(
        r'signingConfig\s*=\s*signingConfigs\.getByName\(\s*"debug"\s*\)',
        'signingConfig = signingConfigs.getByName("release")',
        text,
    )
    if n == 0:
        if 'signingConfigs.getByName("release")' in text:
            print("release signingConfig already wired; nothing to replace.")
        else:
            # 打印上下文帮助排查，但不强退——部分模板写法不同。
            print(
                "WARNING: could not find 'signingConfig = signingConfigs.getByName(\"debug\")'.",
                file=sys.stderr,
            )
            print(
                "Please inspect android/app/build.gradle.kts buildTypes.release manually.",
                file=sys.stderr,
            )
    else:
        text = new_text
        print(f"Replaced debug signingConfig with release ({n} occurrence(s)).")

    GRADLE_KTS.write_text(text, encoding="utf-8")
    print(f"Patched {GRADLE_KTS}")


def patch_groovy() -> None:
    text = GRADLE_GROOVY.read_text(encoding="utf-8")

    def has_release(t: str) -> bool:
        return bool(re.search(r"signingConfigs\s*\{[\s\S]*?release\s*\{", t))

    text = inject_signing_block(text, SIGNING_BLOCK_GROOVY, has_release)

    if "signingConfig signingConfigs.release" in text:
        print("Groovy: release signingConfig already wired.")
    else:
        new_text = text.replace(
            "signingConfig signingConfigs.debug",
            "signingConfig signingConfigs.release",
        )
        if new_text == text:
            print(
                "WARNING: could not find 'signingConfig signingConfigs.debug'.",
                file=sys.stderr,
            )
        else:
            text = new_text
            print("Groovy: replaced debug signingConfig with release.")

    GRADLE_GROOVY.write_text(text, encoding="utf-8")
    print(f"Patched {GRADLE_GROOVY}")


def main() -> None:
    if GRADLE_KTS.exists():
        patch_kts()
    elif GRADLE_GROOVY.exists():
        patch_groovy()
    else:
        fail(
            "neither android/app/build.gradle.kts nor android/app/build.gradle found"
        )
    print("Done.")


if __name__ == "__main__":
    main()
