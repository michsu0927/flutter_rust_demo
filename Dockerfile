# Build an Android APK for flutter_rust_demo.
# Versions are pinned to match the scaffold:
#   Flutter 3.50.3 (Dart 3.14.3), compileSdk/targetSdk 36,
#   NDK 28.2.13676358 (flutter.ndkVersion), AGP 9.3.1, Gradle 9.5.0.
FROM ubuntu:24.04

ARG FLUTTER_VERSION=3.50.3
ARG RUST_VERSION=1.100.1
ARG ANDROID_CMDLINE_TOOLS=17093898
ARG ANDROID_PLATFORM=36
ARG ANDROID_BUILD_TOOLS=36.0.0
ARG ANDROID_NDK=28.2.13676358

ENV DEBIAN_FRONTEND=noninteractive \
    ANDROID_HOME=/opt/android-sdk \
    ANDROID_SDK_ROOT=/opt/android-sdk \
    ANDROID_NDK_HOME=/opt/android-sdk/ndk/${ANDROID_NDK} \
    FLUTTER_HOME=/opt/flutter \
    RUSTUP_HOME=/opt/rustup \
    CARGO_HOME=/opt/cargo \
    PUB_CACHE=/home/builder/.pub-cache \
    PATH=/opt/flutter/bin:/opt/cargo/bin:/opt/android-sdk/cmdline-tools/latest/bin:/opt/android-sdk/platform-tools:${PATH}

RUN apt-get update && apt-get install -y --no-install-recommends \
        ca-certificates \
        clang \
        cmake \
        curl \
        git \
        libglu1-mesa \
        ninja-build \
        openjdk-21-jdk-headless \
        pkg-config \
        unzip \
        xz-utils \
        zip \
    && rm -rf /var/lib/apt/lists/* \
    && useradd --create-home --shell /bin/bash builder

# Flutter SDK (pinned).
RUN curl -fsSL -o /tmp/flutter.tar.xz \
        "https://storage.googleapis.com/flutter_infra_release/releases/stable/linux/flutter_linux_${FLUTTER_VERSION}-stable.tar.xz" \
    && tar --no-same-owner -xJf /tmp/flutter.tar.xz -C /opt \
    && rm /tmp/flutter.tar.xz \
    && git config --global --add safe.directory /opt/flutter

# Android SDK command-line tools + platform / build-tools / NDK, licenses accepted.
RUN mkdir -p "${ANDROID_HOME}/cmdline-tools" \
    && curl -fsSL -o /tmp/cmdline-tools.zip \
        "https://dl.google.com/android/repository/commandlinetools-linux-${ANDROID_CMDLINE_TOOLS}_latest.zip" \
    && unzip -q /tmp/cmdline-tools.zip -d "${ANDROID_HOME}/cmdline-tools" \
    && mv "${ANDROID_HOME}/cmdline-tools/cmdline-tools" "${ANDROID_HOME}/cmdline-tools/latest" \
    && rm /tmp/cmdline-tools.zip \
    && yes | sdkmanager --licenses > /dev/null \
    && sdkmanager \
        "platform-tools" \
        "platforms;android-${ANDROID_PLATFORM}" \
        "build-tools;${ANDROID_BUILD_TOOLS}" \
        "ndk;${ANDROID_NDK}"

# Rust toolchain + Android targets (cargokit cross-compiles the rust/ crate).
RUN curl -fsSL https://sh.rustup.rs \
        | sh -s -- -y --profile minimal --default-toolchain "${RUST_VERSION}" \
    && rustup target add \
        aarch64-linux-android \
        armv7-linux-androideabi \
        x86_64-linux-android

# Precache Flutter Android artifacts so the first build is faster.
RUN flutter config --no-analytics --android-sdk "${ANDROID_HOME}" \
    && flutter precache --android \
    && chown -R builder:builder /opt/flutter /opt/android-sdk /opt/rustup /opt/cargo /home/builder

# Pre-create named-volume mount points owned by builder so fresh Docker volumes
# inherit builder:builder ownership instead of root:root.
ENV GRADLE_USER_HOME=/home/builder/.gradle
RUN mkdir -p "${GRADLE_USER_HOME}" "${PUB_CACHE}" "${CARGO_HOME}/registry" "${CARGO_HOME}/git" /dist \
    && chown -R builder:builder "${GRADLE_USER_HOME}" "${PUB_CACHE}" "${CARGO_HOME}/registry" "${CARGO_HOME}/git" /dist

COPY docker/build-apk.sh /usr/local/bin/build-apk
RUN sed -i 's/\r$//' /usr/local/bin/build-apk && chmod +x /usr/local/bin/build-apk

USER builder

# Disable Flutter analytics and configure android-sdk for the builder user
# (line 70 ran as root, whose config lives under /root).
RUN flutter --disable-analytics \
    && flutter config --no-analytics --android-sdk "${ANDROID_HOME}"

# Pre-download the pinned Gradle distribution into GRADLE_USER_HOME so both the
# image and fresh gradle-cache volumes inherit builder ownership and Gradle 9.5.0.
# Uses Flutter's precached wrapper (android/gradlew is gitignored on fresh clones)
# and copies only gradle-wrapper.properties for optimal Docker layer caching.
COPY --chown=builder:builder android/gradle/wrapper/gradle-wrapper.properties /tmp/gradle-prewarm/gradle/wrapper/gradle-wrapper.properties
RUN cp /opt/flutter/bin/cache/artifacts/gradle_wrapper/gradlew /tmp/gradle-prewarm/gradlew \
    && cp /opt/flutter/bin/cache/artifacts/gradle_wrapper/gradle/wrapper/gradle-wrapper.jar /tmp/gradle-prewarm/gradle/wrapper/gradle-wrapper.jar \
    && chmod +x /tmp/gradle-prewarm/gradlew \
    && /tmp/gradle-prewarm/gradlew -p /tmp/gradle-prewarm --no-daemon --version \
    && rm -rf /tmp/gradle-prewarm

WORKDIR /app
COPY --chown=builder:builder . /app
ENTRYPOINT ["/usr/local/bin/build-apk"]
