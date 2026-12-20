#!/usr/bin/env bash
# 合并 setup job 的两个 step：生成 matrix + root_config
# 必需 env：ENABLE_KERNELSU ENABLE_KERNELSU_NEXT ENABLE_BAKASU
#          ENABLE_BBR ENABLE_DROIDSPACE ENABLE_SUSFS ENABLE_NOMOUNT
#          ENABLE_LXC_DOCKER ENABLE_KVM RUN_NUMBER
set -euo pipefail

ROOTS=()
[ "${ENABLE_KERNELSU:-false}"      = "true" ] && ROOTS+=("kernelsu")
[ "${ENABLE_KERNELSU_NEXT:-false}" = "true" ] && ROOTS+=("kernelsu_next")
[ "${ENABLE_BAKASU:-false}"        = "true" ] && ROOTS+=("bakasu")

COUNT=${#ROOTS[@]}

if [ "$COUNT" -eq 0 ]; then
  {
    echo "matrix=[]"
    echo "total=0"
    echo "tag="
    echo "feature_suffix="
    echo "tag_features="
    echo "root_config=none"
    echo "root_count=0"
    echo "root_list=[]"
    echo "enable_bakasu=false"
    echo "enable_kernelsu_next=false"
    echo "enable_kernelsu=false"
  } >> "$GITHUB_OUTPUT"
  {
    echo "ROOT_CONFIG=none"
    echo "ROOT_COUNT=0"
    echo "ROOT_LIST=[]"
    echo "BAKASU_ENABLED=false"
    echo "KERNELSU_NEXT_ENABLED=false"
    echo "KERNELSU_ENABLED=false"
  } >> "$GITHUB_ENV"
  echo "⚠️ 未选择任何 Root 管理器，跳过构建"
  exit 0
fi

SUSFS_EFFECTIVE="false"
if [ "${ENABLE_SUSFS:-false}" = "true" ] && [[ " ${ROOTS[*]} " == *" bakasu "* ]]; then
  SUSFS_EFFECTIVE="true"
elif [ "${ENABLE_SUSFS:-false}" = "true" ]; then
  echo "⚠️ 勾选了 SUSFS，但未选择 bakasu；SUSFS 仅 BakaSU 支持，将被忽略"
fi

FUNC_SUFFIX=""
[ "${ENABLE_LXC_DOCKER:-false}" = "true" ] && FUNC_SUFFIX="${FUNC_SUFFIX}-Docker"
[ "${ENABLE_KVM:-false}"        = "true" ] && FUNC_SUFFIX="${FUNC_SUFFIX}-KVM"
[ "${ENABLE_BBR:-false}"        = "true" ] && FUNC_SUFFIX="${FUNC_SUFFIX}-BBR"
[ "${ENABLE_DROIDSPACE:-false}" = "true" ] && FUNC_SUFFIX="${FUNC_SUFFIX}-DroidSpace"
[ "${ENABLE_NOMOUNT:-false}"    = "true" ] && FUNC_SUFFIX="${FUNC_SUFFIX}-NoMount"

MATRIX="[]"
for root in "${ROOTS[@]}"; do
  case "$root" in
    bakasu)        NAME="PFGM00-MT6833-BakaSU" ;;
    kernelsu_next) NAME="PFGM00-MT6833-KernelSU-Next" ;;
    *)             NAME="PFGM00-MT6833-RKSU" ;;
  esac
  NAME="${NAME}${FUNC_SUFFIX}"
  local_susfs="false"
  if [ "$root" = "bakasu" ] && [ "$SUSFS_EFFECTIVE" = "true" ]; then
    NAME="${NAME}-SUSFS"
    local_susfs="true"
  fi
  ENTRY=$(jq -cn --arg root "$root" --arg artifact "$NAME" --argjson susfs "$local_susfs" \
    '{root:$root, artifact:$artifact, susfs:$susfs}')
  MATRIX=$(echo "$MATRIX" | jq -c ". + [$ENTRY]")
done

TAG="r${RUN_NUMBER}"

TAG_FEATURES=""
[ "${ENABLE_BBR:-false}"        = "true" ] && TAG_FEATURES="${TAG_FEATURES}-bbr"
[ "${ENABLE_DROIDSPACE:-false}" = "true" ] && TAG_FEATURES="${TAG_FEATURES}-droidspace"
[ "${ENABLE_NOMOUNT:-false}"    = "true" ] && TAG_FEATURES="${TAG_FEATURES}-nomount"
[ "$SUSFS_EFFECTIVE"            = "true" ] && TAG_FEATURES="${TAG_FEATURES}-susfs"

ROOT_CONFIG=$(IFS=,; echo "${ROOTS[*]}")
ROOT_LIST=$(printf '%s\n' "${ROOTS[@]}" | jq -R . | jq -s -c .)

BAKASU_ENABLED=false
KERNELSU_NEXT_ENABLED=false
KERNELSU_ENABLED=false
for r in "${ROOTS[@]}"; do
  case "$r" in
    bakasu)        BAKASU_ENABLED=true ;;
    kernelsu_next) KERNELSU_NEXT_ENABLED=true ;;
    kernelsu)      KERNELSU_ENABLED=true ;;
  esac
done

{
  echo "matrix=$MATRIX"
  echo "total=$COUNT"
  echo "tag=$TAG"
  echo "feature_suffix=$FUNC_SUFFIX"
  echo "tag_features=$TAG_FEATURES"
  echo "root_config=$ROOT_CONFIG"
  echo "root_count=$COUNT"
  echo "root_list=$ROOT_LIST"
  echo "enable_bakasu=$BAKASU_ENABLED"
  echo "enable_kernelsu_next=$KERNELSU_NEXT_ENABLED"
  echo "enable_kernelsu=$KERNELSU_ENABLED"
} >> "$GITHUB_OUTPUT"

{
  echo "ROOT_CONFIG=$ROOT_CONFIG"
  echo "ROOT_COUNT=$COUNT"
  echo "ROOT_LIST=$ROOT_LIST"
  echo "BAKASU_ENABLED=$BAKASU_ENABLED"
  echo "KERNELSU_NEXT_ENABLED=$KERNELSU_NEXT_ENABLED"
  echo "KERNELSU_ENABLED=$KERNELSU_ENABLED"
} >> "$GITHUB_ENV"

echo "Matrix: $MATRIX"
echo "Tag: $TAG"
echo "Feature Suffix: $FUNC_SUFFIX"
echo "SUSFS effective: $SUSFS_EFFECTIVE"