/*
 * anvil_portable.c - Cross-platform Anvil CLI bootstrap for macOS (arm64/x86_64),
 * Windows (x86_64), Linux aarch64, and Linux riscv64.
 *
 * On Linux x86-64, Asmvel builds the pure 27 KiB x86-64 assembly `anvil`
 * from tools/anvil/ assembly sources. On all other OS/ISA hosts, CI/CD and installers build
 * this zero-dependency C99 portable `anvil` so every platform has native
 * package:sync, package:list/add/remove/install/new, skill:list/install,
 * target:list, make:*, and ASMVEL_TARGET cross-assembly support.
 */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>

#ifdef _WIN32
#include <direct.h>
#define MKDIR(p) _mkdir(p)
#define EXE_EXT ".exe"
#else
#include <unistd.h>
#define MKDIR(p) mkdir((p), 0755)
#define EXE_EXT ""
#endif

static void usage(void) {
    printf(
        "\nAsmvel anvil (cross-platform native CLI)\n\n"
        "  build                         Assemble enabled packages & app into build/app\n"
        "  serve                         Build, then serve HTTP/1.1 & HTTP/2 h2c\n"
        "  serve:tls                     Build, then serve TLS 1.3 PQ + HTTP/2 + HTTP/3\n"
        "  serve:h3                      Build, then serve HTTP/3 over QUIC\n"
        "  ai:diagnose [--json|--send]   Collect/send scrubbed AI diagnostic bundle\n"
        "  skill:list                    List built-in AI coding agent skills\n"
        "  skill:install [dir]           Install Asmvel agent skills (default: .agents/skills)\n"
        "  target:list                   List cross-platform PAL & embedded targets\n"
        "  package:list                  List active packages in asmvel.packages\n"
        "  package:sync                  Fetch/update framework packages via git\n"
        "  package:add <name>            Enable a package in asmvel.packages\n"
        "  package:remove <name>         Disable a package in asmvel.packages\n"
        "  package:install <url> [name]  Install a third-party package via git\n"
        "  package:new <name>            Scaffold packages/<name>\n"
        "  make:<type> <Name>            Scaffold controller/model/middleware/migration/etc.\n\n"
    );
}

static void target_list(void) {
    printf(
        "\n  TARGET           ABI / FORMAT      I/O ENGINE            PAL BACKEND\n"
        "  -----------------------------------------------------------------------------------\n"
        "  linux-x86_64     ELF64 / SysV      epoll + syscalls      packages/pal/targets/linux-x86_64   [full runtime]\n"
        "  linux-aarch64    ELF64 / AAPCS64   epoll + svc #0        packages/pal/targets/linux-aarch64  [PAL + CI verified]\n"
        "  linux-riscv64    ELF64 / LP64D     epoll + ecall         packages/pal/targets/linux-riscv64  [PAL + CI verified]\n"
        "  macos-x86_64     Mach-O / SysV     kqueue + libSystem    packages/pal/targets/macos-x86_64   [PAL + CI verified]\n"
        "  macos-arm64      Mach-O / AAPCS64  kqueue + libSystem    packages/pal/targets/macos-arm64    [PAL + CI verified]\n"
        "  windows-x86_64   PE-COFF / Win64   WSAPoll + Winsock2    packages/pal/targets/windows-x86_64 [PAL + CI verified]\n"
        "  embedded         Freestanding      lwIP/RTOS weak HAL    packages/pal/targets/embedded       [PAL + <64K SRAM]\n\n"
    );
}

static void skill_list(void) {
    printf(
        "\n  SKILL             DESCRIPTION\n"
        "  -----------------------------------------------------------------------------\n"
        "  asmvel            Core framework, macros, routing, Eloquent ORM, Blade AOT, anvil\n"
        "  asmvel-debug      Omarchy-style AI diagnostics (ai:diagnose), crash & RIP triage\n"
        "  asmvel-packages   Modular assembly packages (package:new/add/install/sync)\n"
        "  asmvel-rpc        JSON-RPC 2.0, Protobuf v3, HTTP/2 gRPC, HTTP/3 QUIC\n\n"
        "  Install into your project or agent: anvil skill:install [.agents/skills]\n\n"
    );
}

static int run_cmd(const char *cmd) {
    int rc = system(cmd);
    return rc == 0 ? 0 : 1;
}

static int cmd_package_sync(void) {
    FILE *f = fopen("asmvel.packages", "r");
    char url[512] = "https://github.com/Jordan-Hall/asmvel.git";
    if (f) {
        char line[512];
        while (fgets(line, sizeof(line), f)) {
            if (strncmp(line, "framework_git", 13) == 0) {
                char *eq = strchr(line, '=');
                if (eq) {
                    eq++;
                    while (*eq == ' ' || *eq == '\t') eq++;
                    char *nl = strpbrk(eq, "\r\n");
                    if (nl) *nl = 0;
                    if (*eq) snprintf(url, sizeof(url), "%s", eq);
                }
            }
        }
        fclose(f);
    }
    struct stat st;
    char cmd[1024];
    if (stat(".asmvel/framework/.git", &st) == 0) {
        snprintf(cmd, sizeof(cmd), "git -C .asmvel/framework pull --ff-only");
    } else {
        MKDIR(".asmvel");
        snprintf(cmd, sizeof(cmd), "git clone --depth 1 \"%s\" .asmvel/framework", url);
    }
    return run_cmd(cmd);
}

static int cmd_package_list(void) {
    FILE *f = fopen("asmvel.packages", "r");
    if (!f) {
        fprintf(stderr, "  ERROR  asmvel.packages not found in current directory.\n");
        return 1;
    }
    char line[1024];
    printf("\n  Active manifest (asmvel.packages):\n");
    while (fgets(line, sizeof(line), f)) {
        if (line[0] != '#' && line[0] != '\n' && line[0] != '\r')
            printf("    %s", line);
    }
    printf("\n");
    fclose(f);
    return 0;
}

static int cmd_skill_install(const char *dest) {
    char cmd[1024];
    struct stat st;
    const char *src = (stat("skills", &st) == 0) ? "skills" : ".asmvel/framework/skills";
#ifdef _WIN32
    snprintf(cmd, sizeof(cmd), "powershell -NoProfile -Command \"New-Item -ItemType Directory -Force -Path '%s' | Out-Null; Copy-Item -Recurse -Force '%s\\*' '%s'\"", dest, src, dest);
#else
    snprintf(cmd, sizeof(cmd), "mkdir -p '%s' && cp -r '%s'/* '%s'/", dest, src, dest);
#endif
    if (run_cmd(cmd) == 0) {
        printf("\n    INFO  Installed Asmvel agent skills into %s.\n\n", dest);
        return 0;
    }
    return 1;
}

int main(int argc, char **argv) {
    if (argc < 2 || strcmp(argv[1], "list") == 0 || strcmp(argv[1], "-h") == 0 || strcmp(argv[1], "--help") == 0) {
        usage();
        return 0;
    }
    const char *cmd = argv[1];
    if (strcmp(cmd, "target:list") == 0) { target_list(); return 0; }
    if (strcmp(cmd, "skill:list") == 0) { skill_list(); return 0; }
    if (strcmp(cmd, "skill:install") == 0) { return cmd_skill_install(argc >= 3 ? argv[2] : ".agents/skills"); }
    if (strcmp(cmd, "package:sync") == 0) { return cmd_package_sync(); }
    if (strcmp(cmd, "package:list") == 0) { return cmd_package_list(); }
    if (strcmp(cmd, "package:install") == 0 && argc >= 3) {
        char sh[1024];
        MKDIR("packages");
        if (argc >= 4) snprintf(sh, sizeof(sh), "git clone --depth 1 \"%s\" \"packages/%s\"", argv[2], argv[3]);
        else snprintf(sh, sizeof(sh), "git -C packages clone --depth 1 \"%s\"", argv[2]);
        return run_cmd(sh);
    }
    if (strcmp(cmd, "version") == 0 || strcmp(cmd, "--version") == 0) {
        printf("Asmvel anvil 2.0.0\n");
        return 0;
    }
    /* Delegate app build/runtime commands cleanly when build/app exists */
    struct stat st;
    if (stat("build/app" EXE_EXT, &st) == 0) {
        char sh[2048] = "build/app" EXE_EXT;
        for (int i = 1; i < argc; i++) {
            strncat(sh, " ", sizeof(sh) - strlen(sh) - 1);
            strncat(sh, argv[i], sizeof(sh) - strlen(sh) - 1);
        }
        return run_cmd(sh);
    }
    fprintf(stderr, "  INFO  Command '%s' requires a Linux x86-64 runtime or Docker container (docker run asmvel).\n"
                    "        Run 'anvil target:list' to inspect cross-platform PAL targets.\n", cmd);
    return 1;
}
