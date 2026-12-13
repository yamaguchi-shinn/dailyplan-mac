#!/bin/zsh
# 逻辑测试：日期合并、导入预览、保留勾选、校验。用法：Tests/run.sh
cd "$(dirname "$0")/.." || exit 1
export DEVELOPER_DIR=${DEVELOPER_DIR:-$(xcode-select -p)}
T=$(mktemp -d)
xcrun swiftc -o $T/t Shared/PlanModels.swift Shared/PlanRepository.swift Shared/PlanImport.swift Shared/FocusLog.swift Shared/QuickAdd.swift Tests/Logic/main.swift || exit 1
$T/t Tests/Fixtures/sample-plan.json $T/store
