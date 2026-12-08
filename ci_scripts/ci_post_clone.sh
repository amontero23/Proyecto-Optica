#!/bin/sh
# Xcode Cloud ejecuta este script justo después de clonar el repositorio.
# El .xcodeproj no se versiona: se genera aquí con XcodeGen desde project.yml.
set -e

cd "$CI_PRIMARY_REPOSITORY_PATH"

# Número de build único por ejecución de Xcode Cloud (TestFlight rechaza números repetidos).
if [ -n "$CI_BUILD_NUMBER" ]; then
    sed -i '' -E "s/CURRENT_PROJECT_VERSION: \"[0-9]+\"/CURRENT_PROJECT_VERSION: \"$CI_BUILD_NUMBER\"/" project.yml
fi

brew install xcodegen
xcodegen generate
