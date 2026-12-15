"""Host-architecture-aware toolchains for the Lean sync core and WASI SDK."""

_WASI_SDK_BUILD = """
exports_files(["bin/clang++"])
filegroup(
    name = "all_files",
    srcs = glob(["bin/**", "lib/**", "share/**"]),
    visibility = ["//visibility:public"],
)
"""

def _host_arch(rctx):
    arch = rctx.os.arch.lower()
    if arch in ("aarch64", "arm64"):
        return "arm64"
    if arch in ("x86_64", "amd64"):
        return "x86_64"
    fail("Unsupported host architecture: {}".format(rctx.os.arch))

def _wasi_sdk_macos_impl(rctx):
    arch = _host_arch(rctx)
    if arch == "arm64":
        url = "https://github.com/WebAssembly/wasi-sdk/releases/download/wasi-sdk-33/wasi-sdk-33.0-arm64-macos.tar.gz"
        sha256 = "85c997a2665ead91673b5bb88b7d0df3fc8900df3bfa244f720d478187bbdc78"
        strip_prefix = "wasi-sdk-33.0-arm64-macos"
    else:
        url = "https://github.com/WebAssembly/wasi-sdk/releases/download/wasi-sdk-33/wasi-sdk-33.0-x86_64-macos.tar.gz"
        sha256 = "18f3f201ba9734e6a4455b0b6410690395a55e9ffa9f6f5066f66083a94b93b3"
        strip_prefix = "wasi-sdk-33.0-x86_64-macos"
    rctx.download_and_extract(url = url, sha256 = sha256, stripPrefix = strip_prefix)
    rctx.file("BUILD.bazel", _WASI_SDK_BUILD)

homgram_wasi_sdk_macos = repository_rule(implementation = _wasi_sdk_macos_impl)

def _wasi_sdk_linux_impl(rctx):
    arch = _host_arch(rctx)
    if arch == "arm64":
        url = "https://github.com/WebAssembly/wasi-sdk/releases/download/wasi-sdk-33/wasi-sdk-33.0-arm64-linux.tar.gz"
        sha256 = "4f98ee738c7abb45c81a94d1461fc53cc569d1cd01498951c8184d841a027844"
        strip_prefix = "wasi-sdk-33.0-arm64-linux"
    else:
        url = "https://github.com/WebAssembly/wasi-sdk/releases/download/wasi-sdk-33/wasi-sdk-33.0-x86_64-linux.tar.gz"
        sha256 = "0ba8b5bfaeb2adf3f29bab5841d76cf5318ab8e1642ea195f88baba1abd47bce"
        strip_prefix = "wasi-sdk-33.0-x86_64-linux"
    rctx.download_and_extract(url = url, sha256 = sha256, stripPrefix = strip_prefix)
    rctx.file("BUILD.bazel", _WASI_SDK_BUILD)

homgram_wasi_sdk_linux = repository_rule(implementation = _wasi_sdk_linux_impl)

def _lean_toolchain_impl(rctx):
    arch = _host_arch(rctx)
    os_name = rctx.os.name.lower()
    if os_name in ("mac os x", "macos", "darwin"):
        if arch == "arm64":
            url = "https://github.com/leanprover/lean4/releases/download/v4.34.1/lean-4.34.1-darwin_aarch64.tar.zst"
            sha256 = "65f22a4f047738ec742667b3247e836a86ebf06eabc12655c3dee00637e37866"
            strip_prefix = "lean-4.34.1-darwin_aarch64"
        else:
            url = "https://github.com/leanprover/lean4/releases/download/v4.34.1/lean-4.34.1-darwin.tar.zst"
            sha256 = "c2fee70250444e46c1106a27bddfef948d1e563eef431eaac05bb946b2f73d3a"
            strip_prefix = "lean-4.34.1-darwin"
    elif os_name.startswith("linux"):
        if arch == "arm64":
            url = "https://github.com/leanprover/lean4/releases/download/v4.34.1/lean-4.34.1-linux_aarch64.tar.zst"
            sha256 = "fdb974c2cdb4627e090d5d4007b913e09d13c4868720fb5594e22808b3de9e37"
            strip_prefix = "lean-4.34.1-linux_aarch64"
        else:
            url = "https://github.com/leanprover/lean4/releases/download/v4.34.1/lean-4.34.1-linux.tar.zst"
            sha256 = "47bf4bbd78f70c2e9670598ab7124d92b6efb7330ff33e5fbb4030f6fd72e4e4"
            strip_prefix = "lean-4.34.1-linux"
    else:
        fail("Unsupported host OS for Lean toolchain: {}".format(rctx.os.name))
    rctx.download_and_extract(url = url, sha256 = sha256, stripPrefix = strip_prefix)
    rctx.template("BUILD.bazel", rctx.attr.build_file, {})

homgram_lean_toolchain = repository_rule(
    implementation = _lean_toolchain_impl,
    attrs = {
        "build_file": attr.label(allow_single_file = True),
    },
)
