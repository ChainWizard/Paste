import Foundation

/// A bounded, local shell heuristic. Never consult PATH or invoke a shell.
enum CommandDetector {
    private static let tools = Set("""
    git gh git-lfs ssh scp rsync sftp ssh-keygen ssh-add systemctl journalctl nginx service crontab
    ls cd pwd cp mv mkdir rm rmdir touch chmod chown cat head tail less more ln tar unzip zip gzip
    top htop ps df du free uname whoami kill killall lsof uptime date which man env printenv
    curl wget ping dig nslookup traceroute netstat ifconfig ip ss nc telnet
    docker docker-compose podman kubectl helm minikube k9s
    go gofmt goimports golangci-lint cargo rustc rustup rustfmt
    node npm npx pnpm yarn bun deno python python3 pip pip3 uv poetry conda
    java javac mvn gradle swift swiftc xcodebuild xcrun xcode-select
    mysql psql redis-cli mongosh sqlite3 brew apt apt-get yum dnf pacman port
    aws gcloud az terraform make cmake gcc clang g++ clang++ grep awk sed find jq rg xargs sort uniq cut wc tr tee
    defaults open pbcopy pbpaste launchctl plutil bash zsh sh export source alias echo printf sudo
    vim vi nano tmux screen sshpass nohup watch history diff file base64 openssl
    """.split(whereSeparator: \.isWhitespace).map(String.init))
    private static let verbs = [
        "go": "bug build clean doc env fix fmt generate get install list mod work run telemetry test tool version vet help",
        "git": "add am apply archive bisect blame branch bundle checkout cherry cherry-pick clean clone commit config describe diff fetch filter-branch format-patch fsck gc grep help init log ls-files ls-remote merge mergetool mv notes pull push rebase reflog remote reset restore revert rm show shortlog sparse-checkout stash status submodule switch tag worktree version",
        "cargo": "add bench build check clean clippy doc fetch fix fmt generate init install login metadata new package publish remove run search test tree uninstall update vendor version help b c r t"
    ].mapValues { Set($0.split(separator: " ").map(String.init)) }

    static func tool(in text: String) -> String? {
        guard text.utf8.count <= 16_384 else { return nil }
        var lines = text.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }[...]
        if let first = lines.first, ["```bash", "```sh", "```shell", "```zsh", "```console"].contains(first.lowercased()), lines.last == "```" {
            lines = lines.dropFirst().dropLast()
        }
        var firstTool: String?
        var continued = false
        for var line in lines {
            if line.hasPrefix("#") { continue }
            if (line.first == "$" || line.first == "%" || line.contains("@")),
               let prompt = line.range(of: #"^(?:[\w.-]+@[\w.-]+(?::[^\s]*)?)?[$%#]\s+"#, options: .regularExpression) {
                line.removeSubrange(prompt)
            }
            let continuation = continued
            continued = line.hasSuffix("\\")
            if continuation { continue }
            var words = line.split { $0.isWhitespace || "|&;<>".contains($0) }[...]
            while let word = words.first, word.contains("="),
                  word.range(of: #"^[A-Za-z_]\w*="#, options: .regularExpression) != nil {
                words = words.dropFirst()
            }
            guard let head = words.first else { return nil }
            let tool = String(head)
            let arg = words.dropFirst().first.map(String.init)
            if head.hasPrefix("./") || head.hasPrefix("../") || head.hasPrefix("/") {
                guard !head.hasPrefix("//"), !head.hasPrefix("/*"), head.count > 2, arg != nil || head.hasSuffix(".sh") || head.hasSuffix(".command") || head.hasPrefix("./") else { return nil }
            } else {
                guard tools.contains(tool) else { return nil }
                if let allowed = verbs[tool], let arg, !arg.hasPrefix("-"), !arg.hasPrefix("+"), !allowed.contains(arg) { return nil }
                if tool == "go", arg == nil { return nil }
                if tool == "export", arg?.contains("=") != true, arg?.hasPrefix("-") != true { return nil }
                if ["open", "make", "more", "less", "find", "man", "file", "date", "history", "free", "top", "source", "watch", "screen", "sort", "cut", "head", "tail", "touch", "kill", "which"].contains(tool),
                   let arg, !arg.contains(where: { "-./~$'\"".contains($0) }), words.count > 2 { return nil }
            }
            if firstTool == nil { firstTool = tool }
        }
        return firstTool
    }
}
