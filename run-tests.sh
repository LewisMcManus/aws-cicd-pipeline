#!/bin/bash
#
# run_tests.sh
#
# Pre-deployment validation for the CloudOps dashboard web app, run as part
# of the CodeBuild "post_build" phase (after `mvn package`, so the WAR file
# and target/ directory already exist).
#
# This is deliberately NOT a unit test suite — the app's logic (hostname/IP
# lookup, request counter) lives inline in JSP scriptlets rather than in a
# separate Java class, so it isn't unit-testable without a refactor. Instead,
# this script checks the things that are realistic to check at this level:
#   1. The expected files and folders exist
#   2. index.jsp actually contains the elements it's supposed to
#   3. The Maven build produced what it's supposed to produce
#   4. The CodeDeploy config (appspec.yml + lifecycle hook scripts) is intact
#   5. No obvious hardcoded credentials made it into the artifact
#
# Exit code 0 = every check passed. Exit code 1 = at least one check failed,
# which CodeBuild treats as a build failure and stops the pipeline before
# CodeDeploy ever runs — that's the "build gate" this script provides.

set -euo pipefail
# -e: stop immediately if a command not explicitly checked fails
# -u: treat unset variables as errors rather than silently using an empty string
# -o pipefail: a pipeline (cmd1 | cmd2) fails if EITHER command fails, not just the last one

PASS_COUNT=0
FAIL_COUNT=0

# Small helpers so every check below reads as one line and the pass/fail
# counters stay accurate without repeating the same if/else everywhere.
pass() {
  echo "PASS: $1"
  PASS_COUNT=$((PASS_COUNT + 1))
}

fail() {
  echo "FAIL: $1"
  FAIL_COUNT=$((FAIL_COUNT + 1))
}

# ------------------------------------------------------------------------
# 1. PROJECT STRUCTURE
# Confirms the repo actually has the shape the rest of this script assumes.
# If any of these are missing, later checks would fail anyway with a much
# more confusing error, so we check for them explicitly and fail fast.
# ------------------------------------------------------------------------
echo "==== 1. PROJECT STRUCTURE ===="

[ -d "src/main/webapp" ] && pass "src/main/webapp exists" || fail "src/main/webapp not found"
[ -f "pom.xml" ] && pass "pom.xml exists" || fail "pom.xml not found"
[ -f "src/main/webapp/index.jsp" ] && pass "index.jsp exists" || fail "index.jsp not found"
[ -f "src/main/webapp/css/styles.css" ] && pass "styles.css exists at the path index.jsp references" || fail "css/styles.css missing"
[ -f "src/main/webapp/js/script.js" ] && pass "script.js exists at the path index.jsp references" || fail "js/script.js missing"

# ------------------------------------------------------------------------
# 2. JSP CONTENT VALIDATION
# index.jsp is the actual page being served, so we grep its source to
# confirm the specific elements the dashboard depends on are present:
# the stylesheet/script links, the five info cards, and the navigation.
# This catches the class of bug where a page renders (so it wouldn't be
# caught by a simple "does the file exist" check) but is missing content
# because of a bad merge, a typo in a tag, or an accidental deletion.
# ------------------------------------------------------------------------
echo ""
echo "==== 2. JSP CONTENT VALIDATION ===="

JSP="src/main/webapp/index.jsp"

if [ -f "$JSP" ]; then
  grep -q 'href="css/styles.css"' "$JSP" && pass "index.jsp links styles.css" || fail "index.jsp missing stylesheet link"
  grep -q 'src="js/script.js"' "$JSP" && pass "index.jsp links script.js" || fail "index.jsp missing script tag"

  # Each of these five cards is a required piece of the dashboard's UI —
  # looping over them keeps this readable instead of five near-identical
  # grep/if blocks.
  for card in "Hostname" "IP Address" "Request Count" "Timestamp" "Status"; do
    grep -q "$card" "$JSP" && pass "index.jsp contains '$card' card" || fail "index.jsp missing '$card' card"
  done

  # The request counter uses AtomicInteger specifically because multiple
  # concurrent requests can hit the same instance at once; a plain int
  # would risk a race condition (two requests reading/incrementing the
  # same value at the same time and losing an increment). This check
  # guards against someone "simplifying" that back to a plain int later.
  grep -q "AtomicInteger" "$JSP" && pass "request counter uses AtomicInteger (thread-safe under concurrent requests)" || fail "AtomicInteger not found — request counter may not be thread-safe"

  for nav in 'href="index.jsp"' 'href="dashboard.jsp"'; do
    grep -q "$nav" "$JSP" && pass "nav link present: $nav" || fail "nav link missing: $nav"
  done
else
  fail "index.jsp not found — skipping content checks"
fi

# ------------------------------------------------------------------------
# 3. BUILD VALIDATION
# Confirms the Maven build itself is healthy and actually produced a
# deployable artifact. This section assumes `mvn package` has already run
# earlier in the CodeBuild build phase — see the note on `mvn test` below.
# ------------------------------------------------------------------------
echo ""
echo "==== 3. BUILD VALIDATION ===="

if mvn -s settings.xml -q validate; then
  pass "pom.xml is well-formed and resolvable"
else
  fail "mvn validate failed — check pom.xml and settings.xml"
fi

if mvn -s settings.xml -q test; then
  pass "mvn test completed with no failures"
else
  fail "mvn test reported failures"
fi
# NOTE: there are currently no JUnit test classes under src/test/java, so
# this step only confirms the test phase of the build runs cleanly — it
# does not yet exercise any real application logic. To get genuine
# coverage here, the hostname/IP/counter logic in index.jsp would need to
# be extracted into a plain Java class first (JSP scriptlet code can't be
# unit tested directly), with a corresponding test class added alongside it.

[ -f "target/nextwork-web-project.war" ] && pass "WAR artifact was produced" || fail "target/nextwork-web-project.war not found — check the build actually ran before this script"

# ------------------------------------------------------------------------
# 4. DEPLOYMENT CONFIG VALIDATION
# appspec.yml tells CodeDeploy which lifecycle hook scripts to run
# (BeforeInstall / ApplicationStart / ApplicationStop). If one of those
# scripts is missing or not executable, CodeDeploy fails partway through
# a deployment — often on live instances, which is a much worse time to
# discover it than here, in the build stage.
# ------------------------------------------------------------------------
echo ""
echo "==== 4. DEPLOYMENT CONFIG VALIDATION ===="

[ -f "appspec.yml" ] && pass "appspec.yml exists" || fail "appspec.yml not found"

for hook_script in "scripts/install_dependencies.sh" "scripts/start_server.sh" "scripts/stop_server.sh"; do
  if [ -f "$hook_script" ]; then
    pass "$hook_script exists"
    [ -x "$hook_script" ] && pass "$hook_script is executable" || fail "$hook_script exists but is not executable (chmod +x needed)"
  else
    fail "$hook_script not found — referenced in appspec.yml hooks"
  fi
done

# ------------------------------------------------------------------------
# 5. SECRETS SCAN
# A lightweight guardrail against the most common way credentials end up
# committed by accident: a literal password string or an AWS access key
# pattern (AKIA...) left in source. This is NOT a substitute for a real
# secrets-scanning tool (e.g. git-secrets, TruffleHog) — it's a cheap,
# fast check that catches obvious mistakes before they reach a public repo.
# ------------------------------------------------------------------------
echo ""
echo "==== 5. SECRETS SCAN ===="

SECRET_PATTERNS='(password\s*=\s*"[^"]+"|AKIA[0-9A-Z]{16}|aws_secret_access_key)'

if grep -rEi "$SECRET_PATTERNS" \
     --include="*.java" --include="*.jsp" --include="*.xml" --include="*.yml" --include="*.js" \
     --exclude-dir=".git" --exclude-dir="target" . ; then
  fail "possible hardcoded credential found — see matches above"
else
  pass "no obvious hardcoded credentials found"
fi

# ------------------------------------------------------------------------
# SUMMARY
# CodeBuild treats a non-zero exit code as a failed build, which stops the
# pipeline before CodeDeploy runs — so this exit code is what actually
# gates deployment, not just informational output.
# ------------------------------------------------------------------------
echo ""
echo "==== SUMMARY ===="
echo "Passed: $PASS_COUNT"
echo "Failed: $FAIL_COUNT"

if [ "$FAIL_COUNT" -gt 0 ]; then
  echo "==== TESTS FAILED ===="
  exit 1
fi

echo "==== ALL TESTS PASSED ===="
exit 0