# Detect OS
OS="$(uname -s)"

# Check if brew is already in PATH
if ! command -v brew >/dev/null 2>&1; then
    if [ "$OS" = "Darwin" ]; then
        # macOS
        if [ -d /opt/homebrew/bin ]; then  # Apple Silicon
            export PATH="/opt/homebrew/bin:/opt/homebrew/sbin:$PATH"
        elif [ -d /usr/local/bin ]; then   # Intel macOS
            export PATH="/usr/local/bin:/usr/local/sbin:$PATH"
        fi

    elif [ "$OS" = "Linux" ]; then
        # Linuxbrew
        if [ -d "$HOME/.linuxbrew/bin" ]; then
            export PATH="$HOME/.linuxbrew/bin:$HOME/.linuxbrew/sbin:$PATH"
        elif [ -d "/home/linuxbrew/.linuxbrew/bin" ]; then
            export PATH="/home/linuxbrew/.linuxbrew/bin:/home/linuxbrew/.linuxbrew/sbin:$PATH"
        fi
    fi
fi

