#!/bin/zsh -f
exec /bin/zsh -f "${0:A:h}/lib/manage.zsh" uninstall "$@"
