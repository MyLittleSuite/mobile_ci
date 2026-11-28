FROM ubuntu:24.04 AS base

SHELL ["/bin/bash", "-c"]

## Set timezone to UTC
RUN ln -sf /usr/share/zoneinfo/Etc/UTC /etc/localtime

## Set locale
RUN apt-get update && apt-get -y install locales && \
    locale-gen en_US.UTF-8 || true
ENV LANG=en_US.UTF-8

## Install common dependencies
RUN apt-get update && apt-get install --no-install-recommends -y \
  build-essential \
  ca-certificates \
  curl \
  file \
  git \
  libcurl4 libcurl4-openssl-dev \
  libyaml-0-2 \
  libgmp-dev \
  libreadline-dev \
  libssl-dev \
  ssh \
  unzip \
  wget \
  zlib1g-dev && \
  update-ca-certificates

## Install Dart
ARG dart=false
ARG dart_arch=x64
ARG dart_sdk=/usr/lib/dart
ARG dart_version=3.14.1
RUN if [ $dart = true ] ; \
  then \
    echo "Installing Dart SDK"; \
    mkdir -p ${dart_sdk} && \
    wget --quiet --output-document=/tmp/dartsdk-linux-${dart_arch}-release.zip https://storage.googleapis.com/dart-archive/channels/stable/release/${dart_version}/sdk/dartsdk-linux-${dart_arch}-release.zip && \
    unzip -q /tmp/dartsdk-linux-${dart_arch}-release.zip -d ${dart_sdk} && \
    rm /tmp/dartsdk-linux-${dart_arch}-release.zip ; \
  else \
    echo "Skipping Dart SDK installation" ; \
  fi

## Clean dependencies
RUN apt-get clean
RUN rm -rf /var/lib/apt/lists/*

ENV PATH=${dart_sdk}/dart-sdk/bin:${PATH}
## ENV does not expand "~": use the absolute path so non-bash shells find pub global executables
ENV PATH=${PATH}:/root/.pub-cache/bin

## Install FVM
RUN if [ $dart = true ] ; \
  then \
    dart pub global activate fvm ; \
  else \
    echo "Skipping FVM installation" ; \
  fi

FROM base AS flutter-test

RUN apt-get update && apt-get install --no-install-recommends -y \
  lcov \
  libsqlite3-dev && \
  apt-get clean && \
  rm -rf /var/lib/apt/lists/*

RUN if [ $dart = true ] ; \
  then \
    dart pub global activate junitreport ; \
  else \
    echo "Skipping junitreport installation" ; \
  fi

## Install Very Good CLI (pub resolves the newest release compatible with the installed Dart SDK)
RUN if [ $dart = true ] ; \
  then \
    dart pub global activate very_good_cli ; \
  else \
    echo "Skipping very_good_cli installation" ; \
  fi

FROM base AS android

## Install Java
RUN apt-get update && apt-get install --no-install-recommends -y \
  openjdk-21-jdk \
  openjdk-17-jdk \
  openjdk-11-jdk \
  openjdk-8-jdk && \
  apt-get clean && \
  rm -rf /var/lib/apt/lists/*

## Install rbenv
ENV RBENV_ROOT "/root/.rbenv"
RUN git clone https://github.com/rbenv/rbenv.git $RBENV_ROOT
ENV PATH "$PATH:$RBENV_ROOT/bin"
ENV PATH "$PATH:$RBENV_ROOT/shims"

## Install jenv
ARG arch=amd64
ENV JENV_ROOT "$HOME/.jenv"
RUN git clone https://github.com/jenv/jenv.git $JENV_ROOT
ENV PATH "$PATH:$JENV_ROOT/bin"
RUN mkdir $JENV_ROOT/versions
ENV JDK_ROOT "/usr/lib/jvm"
RUN jenv add ${JDK_ROOT}/java-8-openjdk-${arch}
RUN jenv add ${JDK_ROOT}/java-11-openjdk-${arch}
RUN jenv add ${JDK_ROOT}/java-17-openjdk-${arch}
RUN jenv add ${JDK_ROOT}/java-21-openjdk-${arch}
RUN jenv global 21
RUN echo 'export PATH="$JENV_ROOT/bin:$PATH"' >> ~/.bashrc
RUN echo 'eval "$(jenv init -)"' >> ~/.bashrc

# Install ruby-build (rbenv plugin)
RUN mkdir -p "$RBENV_ROOT"/plugins
RUN git clone https://github.com/rbenv/ruby-build.git "$RBENV_ROOT"/plugins/ruby-build

# Install ruby envs
RUN echo "install: --no-document" > ~/.gemrc
ENV RUBY_CONFIGURE_OPTS=--disable-install-doc
RUN rbenv install 3.1.1

# Setup default ruby env
RUN rbenv global 3.1.1
RUN gem install bundler:2.3.7

## Install Android SDK
## Do not use cmdline-tools 23.0 (16111833): its sdkmanager delegates to an x86-64 only `android` binary and fails on arm64
ARG android_cmdtools=commandlinetools-linux-15859902_latest.zip
ARG android_home=/opt/android/sdk
ARG android_api=android-37.0
ARG android_build_tools=37.0.0
RUN mkdir -p ${android_home}/cmdline-tools && \
    wget --quiet --output-document=/tmp/${android_cmdtools} https://dl.google.com/android/repository/${android_cmdtools} && \
    unzip -q /tmp/${android_cmdtools} -d ${android_home}/cmdline-tools && \
    mv ${android_home}/cmdline-tools/cmdline-tools ${android_home}/cmdline-tools/latest && \
    rm /tmp/${android_cmdtools}

## Set environment variables
ENV ANDROID_HOME ${android_home}
ENV PATH=${ANDROID_HOME}/emulator:${ANDROID_HOME}/cmdline-tools/latest:${ANDROID_HOME}/cmdline-tools/latest/bin:${ANDROID_HOME}/platform-tools:${PATH}

## Setup Android SDK
RUN mkdir ~/.android && echo '### User Sources for Android SDK Manager' > ~/.android/repositories.cfg
RUN yes | sdkmanager --sdk_root=$ANDROID_HOME --licenses
RUN sdkmanager --sdk_root=$ANDROID_HOME --install \
  "platform-tools" \
  "build-tools;${android_build_tools}" \
  "platforms;${android_api}"

## Install bundletool (AAB -> APK conversion, e.g. `bundletool build-apks --mode=universal` for e2e tests)
## The jar is architecture independent, but the aapt2 embedded in it is an x86-64 binary: on arm64
## install the distro `aapt` package (native /usr/bin/aapt2), which the launcher passes to build-apks
ARG bundletool_version=1.18.3
ARG bundletool_sha256=a099cfa1543f55593bc2ed16a70a7c67fe54b1747bb7301f37fdfd6d91028e29
RUN mkdir -p /opt/bundletool && \
    wget --quiet --output-document=/opt/bundletool/bundletool.jar https://github.com/google/bundletool/releases/download/${bundletool_version}/bundletool-all-${bundletool_version}.jar && \
    echo "${bundletool_sha256}  /opt/bundletool/bundletool.jar" | sha256sum --check --strict -
RUN if [ "$arch" = "arm64" ] ; \
  then \
    apt-get update && \
    apt-get install --no-install-recommends -y aapt && \
    apt-get clean && \
    rm -rf /var/lib/apt/lists/* ; \
  else \
    echo "Skipping distro aapt installation (the aapt2 embedded in bundletool runs on $arch)" ; \
  fi
COPY scripts/bundletool /usr/local/bin/bundletool
