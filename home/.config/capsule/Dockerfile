# The capsule dev image. Layers run cheapest-changing last. No COPY/ADD: the
# build context stays empty, so no host file or credential can enter a layer.

FROM ubuntu:24.04

ENV DEBIAN_FRONTEND=noninteractive \
    TERM=xterm-256color \
    LANG=C.UTF-8

# 1 — apt toolbox. Ubuntu names fd and bat fdfind and batcat, hence the symlinks.
RUN apt-get update \
    && apt-get install -y --no-install-recommends \
        ripgrep fd-find fzf tmux neovim bat git build-essential \
        python3 python3-pip zsh \
        curl ca-certificates sudo openssh-client \
    && ln -sf "$(command -v fdfind)" /usr/local/bin/fd \
    && ln -sf "$(command -v batcat)" /usr/local/bin/bat \
    && rm -rf /var/lib/apt/lists/*

# 2 — eza: not in Ubuntu 24.04's archive; the release for the build architecture
ARG EZA_VERSION=v0.23.5
RUN ARCH="$(uname -m)" \
    && curl -fsSL "https://github.com/eza-community/eza/releases/download/${EZA_VERSION}/eza_${ARCH}-unknown-linux-gnu.tar.gz" \
       | tar -xz -C /usr/local/bin

# 3 — Node: current LTS
RUN curl -fsSL https://deb.nodesource.com/setup_lts.x | bash - \
    && apt-get install -y --no-install-recommends nodejs \
    && rm -rf /var/lib/apt/lists/*

# 4 — agents. OpenCode's installer picks its own place; link it into PATH.
RUN npm install -g @anthropic-ai/claude-code
RUN curl -fsSL https://opencode.ai/install | bash \
    && { command -v opencode > /dev/null \
         || install -m 0755 \
              "$(find /root \( -type f -o -type l \) -name opencode | head -n 1)" \
              /usr/local/bin/opencode; } \
    && command -v opencode > /dev/null

# 5 — oh-my-zsh in /opt, not user-writable, so it never updates itself
ENV ZSH=/opt/oh-my-zsh
RUN sh -c "$(curl -fsSL https://raw.githubusercontent.com/ohmyzsh/ohmyzsh/master/tools/install.sh)" "" --unattended \
    && chmod -R 755 /opt/oh-my-zsh

# 6 — user: unprivileged, passwordless sudo
RUN useradd -m -s "$(command -v zsh)" dev \
    && printf 'dev ALL=(ALL:ALL) NOPASSWD: ALL\n' > /etc/sudoers.d/dev \
    && chmod 0440 /etc/sudoers.d/dev

# 7 — dev's .zshrc, so zsh never shows its newuser prompt
RUN <<'EOS'
cat > /home/dev/.zshrc <<'ZSHRC'
export ZSH=/opt/oh-my-zsh
ZSH_THEME="robbyrussell"
plugins=(git)
source $ZSH/oh-my-zsh.sh
ZSHRC
chown dev:dev /home/dev/.zshrc
EOS

USER dev
WORKDIR /workspace
CMD ["sleep", "infinity"]
