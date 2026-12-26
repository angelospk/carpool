# Blood v0.0.23, pinned by checksum. Ubuntu 20.04 (glibc 2.31), so the binary runs in the PostGIS image.
FROM ubuntu:20.04
ENV DEBIAN_FRONTEND=noninteractive
RUN apt-get update && apt-get install -y --no-install-recommends ca-certificates curl gnupg libc6-dev make git
RUN curl -fsSL https://apt.llvm.org/llvm-snapshot.gpg.key | gpg --dearmor > /usr/share/keyrings/llvm.gpg && \
    echo "deb [signed-by=/usr/share/keyrings/llvm.gpg] http://apt.llvm.org/focal/ llvm-toolchain-focal-16 main" > /etc/apt/sources.list.d/llvm.list && \
    apt-get update && apt-get install -y --no-install-recommends clang-16 lld-16
RUN curl -fsSLO https://github.com/anomalyco/blood/releases/download/v0.0.23/blood-0.0.23-linux-x86_64.tar.gz && \
    echo "22bc7b4896607dfc0d69dab91db54416b94367b81646e77d12054f682866ec9a  blood-0.0.23-linux-x86_64.tar.gz" | sha256sum -c - && \
    mkdir /opt/blood && tar -xzf blood-0.0.23-linux-x86_64.tar.gz -C /opt/blood && rm blood-0.0.23-linux-x86_64.tar.gz
RUN apt-get install -y --no-install-recommends software-properties-common && add-apt-repository -y ppa:git-core/ppa && apt-get update && apt-get install -y git
ENV PATH=/opt/blood:$PATH BLOOD_CC=clang-16 HOME=/root
