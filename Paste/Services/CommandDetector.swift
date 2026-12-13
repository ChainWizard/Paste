import Foundation

/// A bounded, local shell heuristic. Never consult PATH or invoke a shell.
enum CommandDetector {
    private static let tools = Set("""
    git gh git-lfs ssh scp rsync sftp ssh-keygen ssh-add systemctl journalctl nginx service crontab
    ls cd pwd cp mv mkdir rm rmdir touch chmod chown cat head tail less more ln tar unzip zip gzip
    top htop ps df du free uname whoami kill killall pkill pgrep lsof uptime date which man env printenv
    curl wget ping dig nslookup traceroute netstat ifconfig ip ss nc telnet
    docker docker-compose podman kubectl helm minikube k9s
    go gofmt goimports golangci-lint cargo rustc rustup rustfmt
    node npm npx pnpm yarn bun bunx deno python python3 pip pip3 uv uvx poetry conda
    java javac mvn gradle swift swiftc xcodebuild xcrun xcode-select codesign xattr
    mysql psql redis-cli mongosh sqlite3 brew apt apt-get yum dnf pacman port
    aws gcloud az terraform make cmake gcc clang g++ clang++ grep awk sed find jq rg xargs sort uniq cut wc tr tee
    defaults open pbcopy pbpaste launchctl plutil bash zsh sh export source alias echo printf sudo set
    vim vi nano tmux screen sshpass nohup watch history diff file base64 openssl
    """.split(whereSeparator: \.isWhitespace).map(String.init))

    private static let verbs = [
        "go": "bug build clean doc env fix fmt generate get install list mod work run telemetry test tool version vet help",
        "git": "add am apply archive bisect blame branch bundle checkout cherry cherry-pick clean clone commit config describe diff fetch filter-branch format-patch fsck gc grep help init log ls-files ls-remote merge mergetool mv notes pull push rebase reflog remote reset restore revert rm show shortlog sparse-checkout stash status submodule switch tag worktree version",
        "cargo": "add bench build check clean clippy doc fetch fix fmt generate init install login metadata new package publish remove run search test tree uninstall update vendor version help b c r t",
        "port": "install uninstall upgrade selfupdate search info list clean outdated activate deactivate select",
        "poetry": "about add build cache check config debug env export help init install lock new publish remove run search self shell show source update version"
    ].mapValues { Set($0.split(separator: " ").map(String.init)) }

    private static let ambiguousEnglish = Set("""
    open make more less find man file date history free top source watch screen sort cut head tail
    touch kill which cat echo ping service alias zip diff node python java swift poetry
    """.split(whereSeparator: \.isWhitespace).map(String.init))

    private static let makeTargets = Set(["all", "build", "test", "clean", "install", "uninstall", "run", "dev", "lint", "fmt", "format", "check", "release", "help", "docs", "dist", "deploy"])
    private static let serviceActions = Set(["start", "stop", "restart", "reload", "status", "enable", "disable"])
    private static let swiftVerbs = Set(["build", "run", "test", "package", "repl", "format", "experimental-sdk", "sdk"])
    private static let wrappers = Set(["sudo", "env", "nohup"])
    private static let wrapperValueFlags = Set(["-u", "-g", "-h", "-p", "-r", "-t", "-C", "-U"])
    private static let shellControl = Set(["if", "elif", "else", "then", "fi", "for", "while", "until", "do", "done", "case", "esac", "local", "unset", "return", "exit", "}", "{"])
    private static let scriptExtensions = Set(["sh", "bash", "zsh", "command"])
    private static let nonExecutableExtensions = Set([
        "md", "txt", "json", "yaml", "yml", "toml", "xml", "html", "htm", "css", "scss", "less",
        "swift", "go", "rs", "ts", "tsx", "js", "jsx", "c", "cc", "cpp", "h", "hpp", "m", "mm", "java", "kt",
        "png", "jpg", "jpeg", "gif", "webp", "svg", "ico", "pdf", "doc", "docx", "xls", "xlsx", "csv",
        "log", "lock", "env", "plist", "xcodeproj", "xcworkspace", "app"
    ])

    static func tool(in text: String) -> String? {
        guard text.utf8.count <= 16_384 else { return nil }
        var lines = text.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }[...]
        var hasShellHint = false
        if let first = lines.first, ["```bash", "```sh", "```shell", "```zsh", "```console"].contains(first.lowercased()), lines.last == "```" {
            lines = lines.dropFirst().dropLast()
            hasShellHint = true
        }
        var firstTool: String?
        var continued = false
        var openQuote: Character?
        for var line in lines {
            if openQuote != nil {
                updateQuote(line, openQuote: &openQuote)
                continued = line.hasSuffix("\\")
                continue
            }
            if line.hasPrefix("#") {
                if line.hasPrefix("#!"), line.range(of: #"(?:bash|zsh|sh)\b"#, options: .regularExpression) != nil {
                    hasShellHint = true
                }
                continue
            }
            var hadPrompt = false
            if (line.first == "$" || line.first == "%" || line.contains("@")),
               let prompt = line.range(of: #"^(?:[\w.-]+@[\w.-]+(?::[^\s]*)?[$%#]|[$%])\s+"#, options: .regularExpression) {
                line.removeSubrange(prompt)
                hadPrompt = true
            }
            let continuation = continued
            continued = line.hasSuffix("\\")
            if continuation {
                updateQuote(line, openQuote: &openQuote)
                continue
            }
            var words = line.split { $0.isWhitespace || "|&;<>".contains($0) }[...]
            var hadAssignment = false
            while let word = words.first, word.contains("="),
                  word.range(of: #"^[A-Za-z_]\w*="#, options: .regularExpression) != nil {
                words = words.dropFirst()
                hadAssignment = true
            }
            if words.isEmpty {
                guard hadAssignment else { return nil }
                updateQuote(line, openQuote: &openQuote)
                continue
            }
            if shellControl.contains(String(words.first!)) {
                guard hasShellHint || lines.count > 1, !line.hasSuffix("{") else { return nil }
                updateQuote(line, openQuote: &openQuote)
                continue
            }
            while let head = words.first, wrappers.contains(String(head)) {
                if head == "env", words.count == 1 { break }
                words = words.dropFirst()
                while let next = words.first {
                    let token = String(next)
                    if token.hasPrefix("-") {
                        words = words.dropFirst()
                        if wrapperValueFlags.contains(token), !words.isEmpty { words = words.dropFirst() }
                    } else if token.contains("="), token.range(of: #"^[A-Za-z_]\w*="#, options: .regularExpression) != nil {
                        words = words.dropFirst()
                    } else {
                        break
                    }
                }
            }
            guard let head = words.first else { return nil }
            let tool = String(head)
            let args = words.dropFirst().map(String.init)
            let arg = args.first
            if head.hasPrefix("./") || head.hasPrefix("../") || head.hasPrefix("/") {
                guard isLikelyPathCommand(tool, arg: arg, hasContext: hadPrompt || hasShellHint) else { return nil }
            } else {
                guard tools.contains(tool) else { return nil }
                if let allowed = verbs[tool], let arg, !arg.hasPrefix("-"), !arg.hasPrefix("+"), !allowed.contains(arg) { return nil }
                if tool == "go", arg == nil { return nil }
                if tool == "export", arg?.contains("=") != true, arg?.hasPrefix("-") != true { return nil }
                if tool == "set", arg?.hasPrefix("-") != true, arg?.hasPrefix("+") != true { return nil }
                if ambiguousEnglish.contains(tool), !hadPrompt, !hasShellHint {
                    guard isLikelyShellUsage(tool: tool, args: args, line: line) else { return nil }
                }
            }
            updateQuote(line, openQuote: &openQuote)
            if firstTool == nil { firstTool = tool }
        }
        return firstTool
    }

    private static func isLikelyPathCommand(_ path: String, arg: String?, hasContext: Bool) -> Bool {
        guard !path.hasPrefix("//"), !path.hasPrefix("/*"), !path.hasSuffix("/"), path.count > 2 else { return false }
        let ext = URL(fileURLWithPath: path).pathExtension.lowercased()
        guard !nonExecutableExtensions.contains(ext) else { return false }
        if path.hasPrefix("/") {
            return scriptExtensions.contains(ext) || path.hasPrefix("/bin/") || path.hasPrefix("/sbin/")
                || path.contains("/bin/") || path.contains("/sbin/")
        }
        if scriptExtensions.contains(ext) || arg != nil || hasContext { return true }
        let relative = path.hasPrefix("./") ? String(path.dropFirst(2)) : String(path.dropFirst(3))
        return !relative.contains("/") && ext.isEmpty
    }

    private static func isLikelyShellUsage(tool: String, args: [String], line: String) -> Bool {
        if line.contains(where: { "|&;<>`".contains($0) }) || line.contains("$(") { return true }
        guard let first = args.first else { return false }
        switch tool {
        case "make":
            if args.count == 1 && makeTargets.contains(first) { return true }
        case "service":
            return args.count == 2 && serviceActions.contains(args[1])
        case "swift":
            if swiftVerbs.contains(first) { return true }
        case "poetry":
            if verbs["poetry"]?.contains(first) == true { return true }
        case "which", "man":
            return args.count == 1 && (tools.contains(first) || first.hasPrefix("-"))
        case "kill":
            return args.allSatisfy { $0.hasPrefix("-") || $0.allSatisfy(\.isNumber) }
        case "ping":
            return args.contains { $0.hasPrefix("-") || ($0.contains(".") && !$0.hasSuffix(".")) || $0 == "localhost" }
        case "alias":
            return args.contains { $0.contains("=") || $0.hasPrefix("-") }
        case "source":
            return args.count == 1 && (first.contains("/") || first.hasPrefix("~") || first.hasPrefix("$") || (first.contains(".") && !first.hasSuffix(".")))
        default:
            break
        }
        return args.contains { arg in
            if arg.hasPrefix("-") || arg.hasPrefix("+") || arg.hasPrefix(".") || arg.hasPrefix("/") || arg.hasPrefix("~") || arg.hasPrefix("$") || arg.hasPrefix("\"") || arg.hasPrefix("'") { return true }
            if arg.contains("/") || arg.contains("=") || arg.contains("*") || arg.contains("?") { return true }
            return arg.contains(".") && !arg.hasSuffix(".")
        }
    }

    private static func updateQuote(_ line: String, openQuote: inout Character?) {
        var escaped = false
        for ch in line {
            if escaped { escaped = false; continue }
            if let current = openQuote {
                if current == "\"" && ch == "\\" { escaped = true }
                else if ch == current { openQuote = nil }
            } else if ch == "\\" {
                escaped = true
            } else if ch == "\"" || ch == "'" {
                openQuote = ch
            } else if ch == "#" {
                break
            }
        }
    }
}
