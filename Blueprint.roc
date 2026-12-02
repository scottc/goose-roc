app [config] {
    pf: platform "https://github.com/lukewilliamboswell/roc-blueprint/releases/download/0.14.1/G2veMusZmn6j9C9kWKES8ezNGRKUWBxRzoJgUyjeJMya.tar.zst",
}

import pf.Config
import pf.Recipes
import pf.System

# Roc 0.1.0 release archives (https://github.com/roc-lang/roc/releases/tag/0.1.0)
roc : System -> Config.Download
roc = |system| {
    roc_tag = "0.1.0"
    base = "https://github.com/roc-lang/roc/releases/download/${roc_tag}"
    match system {
        "x86_64-linux" =>
            Archive("${base}/roc-linux_x86_64-${roc_tag}.tar.gz", TarGz, "roc-linux_x86_64-${roc_tag}/roc")
        "aarch64-linux" =>
            Archive("${base}/roc-linux_arm64-${roc_tag}.tar.gz", TarGz, "roc-linux_arm64-${roc_tag}/roc")
        "aarch64-darwin" =>
            Archive("${base}/roc-macos_apple_silicon-${roc_tag}.tar.gz", TarGz, "roc-macos_apple_silicon-${roc_tag}/roc")
        "x86_64-darwin" =>
            Archive("${base}/roc-macos_x86_64-${roc_tag}.tar.gz", TarGz, "roc-macos_x86_64-${roc_tag}/roc")
        "x86_64-windows" =>
            Archive("${base}/roc-windows_x86_64-${roc_tag}.zip", Zip, "roc-windows_x86_64-${roc_tag}/roc.exe")
        _ => Unavailable
    }
}

config = [
    Name("goose-roc"),

    Packages("nix", From(NixPackages("github:NixOS/nixpkgs/nixos-unstable"))),
    Packages("goose", From(NixPackages("path:./flakes/goose"))),

    Environment("dev", [
        Programs([
            Fetch("roc", roc),
        ]),
        Tools([
            "goose#goose",
            "nix#zig",
            "nix#cmake",
            "nix#gnumake",
            "nix#gcc",
            "nix#pkg-config",
            "nix#patchelf",
            "nix#file",
            "nix#gdb",
            "nix#binutils",
            "nix#bash",
            "nix#coreutils",
            "nix#findutils",
            "nix#gnused",
            "nix#git",
            "nix#libx11",
            "nix#libxext",
            "nix#libxcursor",
            "nix#libxi",
            "nix#libxrandr",
            "nix#libxfixes",
            "nix#libxrender",
            "nix#libxscrnsaver",
            "nix#libxxf86vm",
            "nix#libxtst",
            "nix#libxkbcommon",
            "nix#libxcb",
            "nix#wayland",
            "nix#wayland-protocols",
            "nix#libffi",
            "nix#dbus",
            "nix#udev",
            "nix#libGL",
            "nix#libglvnd",
            "nix#alsa-lib",
            "nix#vulkan-headers",
            "nix#vulkan-loader",
        ]),
    ]),

    Shell("default", [Use("dev")]),

    Task("setup-goose-home", [Use("dev"), Run(["bash", "scripts/setup-goose-home.sh"])]),
    Task("goose-version", [Use("dev"), Run(["bash", "scripts/with-goose-home.sh", "goose", "version"])]),
    Task("tcc-smoke", [
        Use("dev"),
        Run([
            "bash", "-c",
            "export GOOSE_HOME=$HOME/.cache/goose-home; bash scripts/setup-goose-home.sh; printf 'fn main() { print(\"tcc ok\"); }\\n' > /tmp/t.goose; goose /tmp/t.goose",
        ]),
    ]),
    Task("build-host-glibc", [Use("dev"), Run(["bash", "scripts/build-host-goose-pure-glibc.sh"])]),
    Task("build-mini-doom", [Use("dev"), Run(["bash", "scripts/build-mini-doom.sh"])]),
    Task("run-mini-doom", [Use("dev"), Run(["bash", "scripts/run-mini-doom.sh"])]),
    Task("goose-mini-doom", [
        Use("dev"),
        Run(["bash", "scripts/with-goose-home.sh", "goose", "app/mini_doom/mini_doom.goose"]),
    ]),
]
