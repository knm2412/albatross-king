#!/bin/bash
# Puts the committed web/site folder on https://knm2412.github.io/albatross-king/
set -e; cd "$(dirname "$0")/.."; GH=$(command -v gh || echo "$HOME/.local/bin/gh"); v=$(git rev-parse --short HEAD); p=$(git ls-remote --exit-code origin gh-pages >/dev/null 2>&1 && git fetch -q origin gh-pages && echo "-p FETCH_HEAD" || true)
c=$(git -c user.name=knm2412 -c user.email=374123877+knm2412@users.noreply.github.com commit-tree "$(git rev-parse HEAD:web/site)" $p -m "Site from $v

Co-Authored-By: Claude Opus 5.6 <noreply@anthropic.com>"); git -c credential.helper= -c credential.helper="!$GH auth git-credential" push -q origin "$c:refs/heads/gh-pages"; echo "site $v sent"
