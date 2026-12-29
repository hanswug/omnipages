// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

enum CLICompletionGenerator {
    static func script(for shell: CLIShell) -> String {
        switch shell {
        case .bash:
            #"complete -C 'omnipagesctl __complete bash' omnipagesctl"#
        case .zsh:
            #"""
            #compdef omnipagesctl
            _omnipagesctl() { local -a matches; matches=(${(f)"$(omnipagesctl __complete zsh "$CURRENT" "${words[@]}")"}); (( $#matches )) && compadd -- $matches }
            if [[ $funcstack[1] == _omnipagesctl ]]; then _omnipagesctl "$@"; else compdef _omnipagesctl omnipagesctl; fi
            """#
        }
    }
}
