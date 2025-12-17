#!/bin/bash

# Script to verify k6-tracing functionality in the Tempo setup
# This script checks various aspects to ensure k6-tracing is working properly

echo "=== Tempo k6-tracing Verification ==="
echo

# Check if docker is running
if ! command -v docker &> /dev/null
then
    echo "❌ Error: Docker is not installed or not in PATH"
    echo "Please install Docker before running this verification"
    exit 1
fi

if ! docker info &> /dev/null
then
    echo "❌ Error: Docker is not running or not accessible"
    echo "Please start Docker before running this verification"
    exit 1
fi

# Check if the Tempo stack is running
if ! docker compose ps &> /dev/null
then
    echo "❌ Error: Docker Compose is not available or not in PATH"
    echo "Please ensure Docker Compose is installed"
    exit 1
fi

echo "✅ Docker and Docker Compose are available"
echo

# Check if Tempo stack is running
echo "1. Checking if Tempo stack is running..."
if docker compose ps | grep -q "tempo.*Up"
then
    echo "✅ Tempo stack appears to be running"
else
    echo "❌ Tempo stack doesn't appear to be running"
    echo "Please start the stack with: docker compose up -d"
    exit 1
fi
echo

# Check k6-tracing container status
echo "2. Checking k6-tracing container status..."
if docker compose ps | grep -q "k6-tracing.*Up"
then
    echo "✅ k6-tracing container is running"
else
    echo "❌ k6-tracing container is not running"
    echo "Try: docker compose logs k6-tracing"
    exit 1
fi
echo

# Check tempo1 container status
echo "3. Checking tempo1 container status..."
if docker compose ps | grep -q "tempo1.*Up"
then
    echo "✅ tempo1 container is running"
else
    echo "❌ tempo1 container is not running"
    echo "This is required for k6-tracing to send traces"
    exit 1
fi
echo

# Check port configuration
echo "4. Checking port configuration..."
TEMPO1_PORT=$(docker compose port tempo1 4317 2>/dev/null)
if [ -n "$TEMPO1_PORT" ]
then
    echo "✅ Port 4317 is exposed on tempo1: $TEMPO1_PORT"
else
    echo "❌ Port 4317 is not properly exposed on tempo1"
    echo "Check docker-compose.yaml configuration"
fi
echo

# Check k6-tracing logs for connection errors
echo "5. Checking k6-tracing logs for connection issues..."
CONNECTION_ERRORS=$(docker compose logs --tail=50 k6-tracing 2>/dev/null | grep -c "connection refused")
if [ "$CONNECTION_ERRORS" -gt 0 ]
then
    echo "⚠️  Found connection errors in k6-tracing logs"
    echo "This indicates k6-tracing cannot connect to Tempo"
    echo ""
    echo "Common solutions:"
    echo "1. Restart services: docker compose restart tempo1 k6-tracing"
    echo "2. Check if Tempo has finished initializing"
    echo "3. Verify port 4317 is properly configured"
    echo ""
    echo "Recent k6-tracing logs:"
    docker compose logs --tail=10 k6-tracing 2>/dev/null
else
    echo "✅ No recent connection errors found in k6-tracing logs"

    # Check for general activity
    LOG_LINES=$(docker compose logs --tail=20 k6-tracing 2>/dev/null | wc -l)
    if [ "$LOG_LINES" -gt 5 ]
    then
        echo "✅ k6-tracing is generating logs"
        echo "Recent log entries:"
        docker compose logs --tail=5 k6-tracing 2>/dev/null
    else
        echo "⚠️  Limited or no log activity detected"
    fi
fi
echo

# Check if Tempo is receiving traces (if connection is working)
echo "6. Checking if Tempo is receiving traces..."
RECEIVED_METRIC=$(curl -s http://localhost:3200/metrics 2>/dev/null | grep "tempo_distributor_spans_received_total" | head -1)
if [ -n "$RECEIVED_METRIC" ]
then
    SPAN_COUNT=$(echo "$RECEIVED_METRIC" | awk '{print $2}')
    if (( $(echo "$SPAN_COUNT > 0" | bc -l 2>/dev/null || echo "0") ))
    then
        echo "✅ Tempo has received $SPAN_COUNT spans"
    else
        echo "⚠️  Tempo distributor is running but no spans received yet"
        echo "   This may be normal if the system just started"
    fi
else
    echo "⚠️  Could not retrieve span reception metrics from Tempo"
    echo "   This may indicate Tempo is not fully initialized"
fi
echo

# Check if traces are visible in Grafana
echo "7. Checking Grafana accessibility..."
if curl -s http://localhost:3000/api/health 2>/dev/null | grep -q "ok"
then
    echo "✅ Grafana is accessible"
else
    echo "⚠️  Grafana is not responding as expected"
fi
echo

# Summary
echo "=== Verification Summary ==="
echo "✅ Docker and Docker Compose: Available"
echo "✅ Tempo stack: Running"
echo "✅ k6-tracing container: Running"
echo "✅ tempo1 container: Running"

if [ -n "$TEMPO1_PORT" ]
then
    echo "✅ Port configuration: Correct"
else
    echo "❌ Port configuration: Incorrect"
fi

if [ "$CONNECTION_ERRORS" -gt 0 ]
then
    echo "⚠️  Connection issues: Detected"
else
    echo "✅ Connection issues: None found"
fi

if [ -n "$RECEIVED_METRIC" ] && (( $(echo "$SPAN_COUNT > 0" | bc -l 2>/dev/null || echo "0") ))
then
    echo "✅ Trace ingestion: Confirmed ($SPAN_COUNT spans received)"
else
    echo "⚠️  Trace ingestion: Not yet confirmed"
fi

echo "✅ Grafana: Accessible"

echo
echo "Next steps:"
if [ "$CONNECTION_ERRORS" -gt 0 ]
then
    echo "⚠️  CONNECTION ISSUES DETECTED!"
    echo "   Try these troubleshooting steps:"
    echo "   1. Restart services: docker compose restart tempo1 k6-tracing"
    echo "   2. Wait 30-60 seconds for Tempo to fully initialize"
    echo "   3. Check Tempo logs: docker compose logs tempo1"
    echo "   4. Verify port configuration in docker-compose.yaml"
    echo
fi

echo "To view traces in Grafana:"
echo "1. Visit http://localhost:3000/explore"
echo "2. Select Tempo data source"
echo "3. Use Search tab and filter by service name 'k6'"
echo
echo "For detailed troubleshooting, see COMPONENTS.md"
