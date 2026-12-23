#!/bin/zsh
# Developer IDで署名し，公証チケットをstapleしたMac版をzipにする．
# XcodeのApple Accountsで配布チームにサインインし，PLINTH_TEAM_IDにteam IDを渡す．
set -euo pipefail
cd "${0:A:h:h}"
plinth_usage="Usage: PLINTH_TEAM_ID=<team ID> zsh scripts/build-notarized-app.sh [<version>] <build>"
if [[ $# -eq 1 && ($1 == -h || $1 == --help) ]]; then
	print -r -- "$plinth_usage"
	exit 0
fi
if [[ $# -eq 1 ]]; then
	plinth_build=$1
	plinth_resolve_args=(--build="$plinth_build")
elif [[ $# -eq 2 ]]; then
	plinth_build=$2
	plinth_resolve_args=(--version="$1" --build="$plinth_build")
else
	print -u2 -r -- "$plinth_usage"
	exit 64
fi
if ! command -v betterleaks >/dev/null; then
	print -u2 -r -- "betterleaks が見つからない．devenvの開発シェルから実行する．"
	exit 1
fi
plinth_scanner_version=$(betterleaks version)
if [[ $plinth_scanner_version != 1.* ]]; then
	print -u2 -r -- "betterleaks $plinth_scanner_version には対応していない．devenvの開発シェルから1系を使う．"
	exit 1
fi
plinth_release_info=$(python3 scripts/resolve-release-version.py "${plinth_resolve_args[@]}")
IFS=$'\t' read -r plinth_version plinth_commit plinth_tag_status <<<"$plinth_release_info"
plinth_team=${PLINTH_TEAM_ID:?Set PLINTH_TEAM_ID to the distribution team ID.}
plinth_work="$PWD/.build/developer-id/$plinth_version-$plinth_build"
plinth_archive="$plinth_work/Plinth.xcarchive"
plinth_app="$plinth_work/notarized/Plinth.app"
plinth_zip="$plinth_work/Plinth-$plinth_version-$plinth_build.zip"
if [[ -e $plinth_work ]]; then
	print -u2 -r -- "$plinth_work already exists. Use a new build number."
	exit 1
fi

# 作業ツリーの生成projectを書き換えないよう，確定したコミットからsourceを展開し，元コミットを記録する．
mkdir -p "$plinth_work/source"
print -r -- "$plinth_commit" >"$plinth_work/source.commit"
git archive "$plinth_commit" Package.swift Resources Sources Tests scripts | tar -x -C "$plinth_work/source"
(cd "$plinth_work/source" && find . -type f -exec shasum -a 256 {} + | sort -k 2) >"$plinth_work/source.sha256"
python3 "$plinth_work/source/scripts/create-xcode-project.py" --developer-id >/dev/null
xcodebuild -quiet -project "$plinth_work/source/Plinth.xcodeproj" -scheme Plinth \
	-configuration Release -destination 'generic/platform=macOS' \
	-derivedDataPath "$plinth_work/derived" -archivePath "$plinth_archive" \
	-allowProvisioningUpdates DEVELOPMENT_TEAM="$plinth_team" \
	MARKETING_VERSION="$plinth_version" CURRENT_PROJECT_VERSION="$plinth_build" archive
# Appleへ送る前に，秘密情報・手元のパス・配らないファイルが入っていないか調べる．
python3 "$plinth_work/source/scripts/check-artifact.py" "$plinth_archive" >&2

# uploadはクラウド管理のDeveloper ID証明書で署名し，公証の受付までを行う．完了は待たない．
plinth_options="$plinth_work/ExportOptions.plist"
plutil -create xml1 "$plinth_options"
plutil -insert method -string developer-id "$plinth_options"
plutil -insert destination -string upload "$plinth_options"
plutil -insert signingStyle -string automatic "$plinth_options"
plutil -insert teamID -string "$plinth_team" "$plinth_options"
xcodebuild -quiet -exportArchive -archivePath "$plinth_archive" \
	-exportOptionsPlist "$plinth_options" -exportPath "$plinth_work/upload" -allowProvisioningUpdates

# 公証の処理中は書き出しが失敗するため，ほかの失敗が出るか上限に達するまで繰り返す．
plinth_log="$plinth_work/notarization.log"
for plinth_attempt in {1..90}; do
	if xcodebuild -exportNotarizedApp -archivePath "$plinth_archive" \
		-exportPath "$plinth_work/notarized" >"$plinth_log" 2>&1; then
		break
	fi
	if ! grep -q "is processing and not ready" "$plinth_log" || ((plinth_attempt == 90)); then
		cat "$plinth_log" >&2
		exit 1
	fi
	sleep 20
done

codesign --verify --deep --strict "$plinth_app" >&2
xcrun stapler validate "$plinth_app" >&2
spctl --assess --type execute "$plinth_app" >&2
ditto -c -k --sequesterRsrc --keepParent "$plinth_app" "$plinth_zip"
# 配るzipの中身と配布用の署名を調べる．
python3 "$plinth_work/source/scripts/check-artifact.py" "$plinth_zip" >&2
print -r -- "$plinth_zip"
if [[ $plinth_tag_status == new ]]; then
	print -u2 -r -- "Tag the source commit after verifying the ZIP:"
	print -u2 -r -- "  git tag -a v$plinth_version $plinth_commit -m 'Plinth $plinth_version'"
	print -u2 -r -- "  git push origin refs/tags/v$plinth_version"
else
	print -u2 -r -- "Tag v$plinth_version already points to $plinth_commit."
fi
