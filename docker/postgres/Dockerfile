# =============================================================================
# Golden Record - Custom PostgreSQL 15 with PL/Python and oracle_fdw
# =============================================================================
#
# This Dockerfile creates a PostgreSQL 15 container with:
# - PL/Python3u extension for Python stored procedures
# - oracle_fdw for accessing Oracle databases as foreign tables
# - rapidfuzz Python library for fuzzy string matching
#
# Note: Using Debian base instead of Alpine for better Oracle IC compatibility
# =============================================================================

FROM postgres:15

LABEL maintainer="Golden Record Project"
LABEL description="PostgreSQL 15 with PL/Python3u, oracle_fdw, and rapidfuzz"

# -----------------------------------------------------------------------------
# Build Arguments
# -----------------------------------------------------------------------------
ARG ORACLE_INSTANTCLIENT_BASIC_URL=https://download.oracle.com/otn_software/linux/instantclient/1919000/instantclient-basic-linux.x64-19.19.0.0.0dbru.zip
ARG ORACLE_INSTANTCLIENT_SDK_URL=https://download.oracle.com/otn_software/linux/instantclient/1919000/instantclient-sdk-linux.x64-19.19.0.0.0dbru.zip

# -----------------------------------------------------------------------------
# Environment Variables
# -----------------------------------------------------------------------------
ENV ORACLE_HOME=/usr/lib/oracle/19.19/client64
ENV LD_LIBRARY_PATH=${ORACLE_HOME}/lib:${LD_LIBRARY_PATH}
ENV PATH=${ORACLE_HOME}/bin:${PATH}

# -----------------------------------------------------------------------------
# Install System Dependencies
# -----------------------------------------------------------------------------
RUN apt-get update && \
    apt-get install -y --no-install-recommends \
    # Build dependencies
    build-essential \
    gcc \
    make \
    postgresql-server-dev-15 \
    python3-dev \
    python3-pip \
    # Oracle Instant Client dependencies (libaio1t64 for Debian Trixie+)
    libaio1t64 \
    wget \
    unzip \
    git \
    ca-certificates \
    # PL/Python dependencies
    postgresql-plpython3-15 \
    && rm -rf /var/lib/apt/lists/* \
    # Create symlink for oracle_fdw compatibility (libaio.so.1 → libaio.so.1t64)
    && ln -sf /usr/lib/x86_64-linux-gnu/libaio.so.1t64 /usr/lib/x86_64-linux-gnu/libaio.so.1

# -----------------------------------------------------------------------------
# Install Oracle Instant Client
# -----------------------------------------------------------------------------
RUN mkdir -p /opt/oracle && \
    cd /opt/oracle && \
    # Download Oracle Instant Client Basic
    wget -q ${ORACLE_INSTANTCLIENT_BASIC_URL} -O instantclient-basic.zip && \
    # Download Oracle Instant Client SDK
    wget -q ${ORACLE_INSTANTCLIENT_SDK_URL} -O instantclient-sdk.zip && \
    # Extract both
    unzip -q instantclient-basic.zip && \
    unzip -q instantclient-sdk.zip && \
    # Cleanup zips
    rm -f instantclient-basic.zip instantclient-sdk.zip && \
    # Move to standard location
    mkdir -p ${ORACLE_HOME} && \
    mv instantclient_19_19/* ${ORACLE_HOME}/ && \
    rmdir instantclient_19_19 && \
    # Create lib subdirectory and move libraries
    mkdir -p ${ORACLE_HOME}/lib && \
    mv ${ORACLE_HOME}/*.so* ${ORACLE_HOME}/lib/ 2>/dev/null || true && \
    # Create symlinks for libraries
    cd ${ORACLE_HOME}/lib && \
    ln -sf libclntsh.so.19.1 libclntsh.so && \
    ln -sf libocci.so.19.1 libocci.so && \
    # Ensure sdk directory is in place
    test -d ${ORACLE_HOME}/sdk || echo "Warning: SDK directory not found"

# -----------------------------------------------------------------------------
# Install Python Dependencies
# -----------------------------------------------------------------------------
RUN pip3 install --no-cache-dir --break-system-packages \
    rapidfuzz==3.5.2 \
    # Useful for debugging
    && python3 -c "import rapidfuzz; print('✓ rapidfuzz installed:', rapidfuzz.__version__)"

# -----------------------------------------------------------------------------
# Copy Golden Record Processor Module
# -----------------------------------------------------------------------------
# Copy the Python module to a location in the Python path
COPY docker/postgres/init/golden_record_processor.py /usr/local/lib/python3.13/dist-packages/
RUN chmod 644 /usr/local/lib/python3.13/dist-packages/golden_record_processor.py && \
    python3 -c "import golden_record_processor; print('✓ golden_record_processor module installed')"

# -----------------------------------------------------------------------------
# Build and Install oracle_fdw
# -----------------------------------------------------------------------------
RUN cd /tmp && \
    git clone --depth 1 --branch ORACLE_FDW_2_6_0 https://github.com/laurenz/oracle_fdw.git && \
    cd oracle_fdw && \
    # Build with explicit ORACLE_HOME
    make && \
    make install && \
    cd / && \
    rm -rf /tmp/oracle_fdw

# -----------------------------------------------------------------------------
# Verify Installation
# -----------------------------------------------------------------------------
RUN echo "Verifying installations..." && \
    python3 -c "import rapidfuzz; print('✓ rapidfuzz version:', rapidfuzz.__version__)" && \
    test -f ${ORACLE_HOME}/lib/libclntsh.so && echo "✓ Oracle Instant Client installed" && \
    test -f /usr/lib/postgresql/15/lib/oracle_fdw.so && echo "✓ oracle_fdw installed" && \
    echo "✓ All dependencies installed successfully"

# -----------------------------------------------------------------------------
# Cleanup
# -----------------------------------------------------------------------------
RUN apt-get remove -y git wget unzip && \
    apt-get autoremove -y && \
    apt-get clean && \
    rm -rf /var/lib/apt/lists/* /tmp/*

# -----------------------------------------------------------------------------
# Health Check
# -----------------------------------------------------------------------------
HEALTHCHECK --interval=30s --timeout=10s --start-period=60s --retries=5 \
    CMD pg_isready -U postgres || exit 1

# -----------------------------------------------------------------------------
# Default Command
# -----------------------------------------------------------------------------
CMD ["postgres"]
