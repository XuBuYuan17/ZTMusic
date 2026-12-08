#!/usr/bin/env python3
"""Prepare an OHOS-only checkout. Never commit the generated Cargo.lock or gen/ohos."""
import json
import pathlib
import re
import subprocess

ROOT = pathlib.Path(__file__).resolve().parents[2]
NATIVE = ROOT / "src-tauri"
TAURI = "e3bf6eb168bacc7bb5c8c32d923bb8beaf77c92b"
WRY = "6aaf4b84b6e420015c6a14f264f1c7399f150392"
TAO = "813572fbe582005e2fb513458bc212842745ceab"
ABILITY = "295a276a699ba2352addc69b8cacb6acd3be6ab1"

def git_dep(repo, rev):
    return '{ git = "https://github.com/' + repo + '", rev = "' + rev + '" }'

def replace_once(text, old, new):
    if text.count(old) != 1:
        raise RuntimeError("Expected exactly one occurrence: " + old)
    return text.replace(old, new, 1)

def prepare():
    manifest = NATIVE / "Cargo.toml"
    text = manifest.read_text()
    if "[patch.crates-io]" in text:
        raise RuntimeError("Run this script only on a clean ZTMusic checkout.")
    text = replace_once(text, 'tauri = { version = "2.11.2", features = [] }',
                        'tauri = ' + git_dep("tauri-apps/tauri", TAURI))
    text = replace_once(text, 'tauri-build = { version = "2.6.2", features = [] }',
                        'tauri-build = ' + git_dep("tauri-apps/tauri", TAURI))
    text = replace_once(text, 'cfg(not(any(target_os = "android", target_os = "ios")))',
                        'cfg(not(any(target_os = "android", target_os = "ios", target_env = "ohos")))')
    text = replace_once(text, 'cfg(target_os = "linux")',
                        'cfg(all(target_os = "linux", not(target_env = "ohos")))')
    # tauri-plugin-log 2.8.0 has non-exhaustive Stdout/Stderr match arms
    # on OHOS (E0004). The plugin is only installed for debug/dev-channel;
    # keep it on supported platforms, omit it from the experimental HAP.
    text = replace_once(text, 'tauri-plugin-log = "2"\n', '')
    text = replace_once(text, '[profile.release]', '''[target.'cfg(not(target_env = "ohos"))'.dependencies]
tauri-plugin-log = "2"

[profile.release]''')
    # Exact constraints prevent a newer registry Wry/Tao from bypassing the patch.
    text = replace_once(text, '[profile.release]', '''[target.'cfg(target_env = "ohos")'.dependencies]
napi-ohos = "1.2"
napi-derive-ohos = "1.2"
wry = { version = "=0.56.0", default-features = false }
tao = { version = "=0.36.0", default-features = false }

[profile.release]''')
    ability = NATIVE / "target" / "ohos-upstream" / "openharmony-ability"
    ability.mkdir(parents=True, exist_ok=True)
    subprocess.run(["git", "init", "-q", str(ability)], check=True)
    subprocess.run(["git", "-C", str(ability), "fetch", "--depth=1",
                    "https://github.com/harmony-contrib/openharmony-ability.git", ABILITY], check=True)
    subprocess.run(["git", "-C", str(ability), "checkout", "--detach", "FETCH_HEAD"], check=True)
    text += "\n[patch.crates-io]\n"
    for crate in ("tauri", "tauri-build", "tauri-codegen", "tauri-runtime",
                  "tauri-runtime-wry", "tauri-macros", "tauri-utils", "tauri-plugin"):
        text += crate + " = " + git_dep("tauri-apps/tauri", TAURI) + "\n"
    text += "wry = " + git_dep("tauri-apps/wry", WRY) + "\n"
    text += "tao = " + git_dep("tauri-apps/tao", TAO) + "\n"
    # The upstream default branch removed the webview feature; use the known
    # compatible revision from richerfu/tauri-demo, including git-source deps.
    text += '\n[patch."https://github.com/harmony-contrib/openharmony-ability.git"]\n'
    for crate, subdir in (("openharmony-ability", "ability"), ("openharmony-ability-derive", "derive")):
        text += crate + ' = { path = "target/ohos-upstream/openharmony-ability/crates/' + subdir + '" }\n'
    manifest.write_text(text)
    for path in (NATIVE / "src").rglob("*.rs"):
        old = path.read_text()
        new = old.replace('cfg(target_os = "linux")',
                          'cfg(all(target_os = "linux", not(target_env = "ohos")))')
        new = new.replace('cfg(not(any(target_os = "linux", target_os = "windows")))',
                          'cfg(not(any(all(target_os = "linux", not(target_env = "ohos")), target_os = "windows")))')
        new = new.replace('cfg(not(any(target_os = "windows", target_os = "linux")))',
                          'cfg(not(any(target_os = "windows", all(target_os = "linux", not(target_env = "ohos")))))')
        if path == NATIVE / "src" / "lib.rs":
            # cfg! is a runtime constant; #[cfg] removes the incompatible
            # plugin reference before name resolution on the OHOS target.
            new = replace_once(new, '            if cfg!(any(debug_assertions, feature = "dev-channel")) {',
                               '            #[cfg(not(target_env = "ohos"))]\n            if cfg!(any(debug_assertions, feature = "dev-channel")) {')
            # ArkWeb requires custom schemes to be registered by the Ability macro
            # before the WebView exists (upstream mobile_entry_point has a fixed list).
            new = replace_once(new, '#[cfg_attr(mobile, tauri::mobile_entry_point)]',
                               '#[cfg_attr(all(mobile, not(target_env = "ohos")), tauri::mobile_entry_point)]')
            new += '''
#[cfg(target_env = "ohos")]
use tauri::ohos::*;

#[cfg(target_env = "ohos")]
#[tauri::ohos::openharmony_ability_derive::ability(webview, protocol = "tauri,ipc,asset,isolation,biliaudio")]
pub fn openharmony(app: tauri::ohos::openharmony_ability::OpenHarmonyApp) {
    tauri::ohos::APP.lock().unwrap().replace(app);
    run();
}
'''
        if new != old:
            path.write_text(new)
            print("OHOS cfg:", path.relative_to(ROOT))
    # Use the existing Vite output; do not pass Windows-only window settings.
    config = {
        "productName": "哲听鸿蒙实验版",
        "identifier": "com.zheting.music.ohostest",
        "build": {"beforeBuildCommand": ""},
        "app": {"windows": [{"label": "main", "title": "哲听", "width": 1100, "height": 720}]}
    }
    (NATIVE / "tauri.ohos-experiment.json").write_text(json.dumps(config, ensure_ascii=False, indent=2) + "\n")
    print("Prepared OHOS-only dependency and platform overlay.")

def configure_project():
    # The generated ArkTS host needs INTERNET for Rust API requests and media.
    module = NATIVE / "gen" / "ohos" / "entry" / "src" / "main" / "module.json5"
    text = module.read_text()
    if "ohos.permission.INTERNET" not in text:
        if re.search(r'["\']?requestPermissions["\']?\s*:', text):
            text, count = re.subn(r'(["\']?requestPermissions["\']?\s*:\s*\[)',
                                  r'\1 {"name":"ohos.permission.INTERNET"},', text, count=1)
        else:
            text, count = re.subn(r'(["\']?module["\']?\s*:\s*\{)',
                                  r'\1\n    "requestPermissions": [{"name":"ohos.permission.INTERNET"}],',
                                  text, count=1)
        if count != 1:
            raise RuntimeError("Could not insert INTERNET permission")
        module.write_text(text)
    print("Verified OHOS INTERNET permission")

def verify_hap():
    import zipfile
    import shutil
    output = ROOT / "ohos-artifacts"
    output.mkdir(exist_ok=True)
    haps = sorted((NATIVE / "gen" / "ohos").rglob("*.hap"))
    if not haps:
        raise RuntimeError("No HAP produced")
    count = 0
    for hap in haps:
        with zipfile.ZipFile(hap) as archive:
            names = archive.namelist()
            libs = [n for n in names if n.endswith("/libapp_lib.so")]
            if "module.json" not in names or "ets/modules.abc" not in names or not libs:
                continue
            for lib in libs:
                with archive.open(lib) as stream:
                    elf = stream.read(20)
                if elf[:4] != b"\x7fELF" or elf[4] != 2 or elf[5] != 1 or int.from_bytes(elf[18:20], "little") != 183:
                    raise RuntimeError("Unexpected non-AArch64 Rust library: " + lib)
        shutil.copy2(hap, output / ("ZTMusic-OHOS-arm64-" + hap.name))
        print("Verified HAP structure and AArch64 app library:", hap)
        count += 1
    if not count:
        raise RuntimeError("No HAP contained module.json, ets/modules.abc and libapp_lib.so")

if __name__ == "__main__":
    import sys
    if sys.argv[1:] == ["prepare"]:
        prepare()
    elif sys.argv[1:] == ["configure-project"]:
        configure_project()
    elif sys.argv[1:] == ["verify-hap"]:
        verify_hap()
    else:
        raise SystemExit("Usage: experiment.py prepare|configure-project|verify-hap")
