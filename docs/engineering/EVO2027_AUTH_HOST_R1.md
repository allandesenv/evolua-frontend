# R1 host correction

Original gate 93 passed, 12 failed, four analyzer infos. Test binding and secure storage mock added to two affected suites; legacy migration assertion now requires secure storage and removal of plaintext. Dio watches user ID rather than token changes to preserve same-owner retry. No security fallback restored. Tests pending; further failures may reveal independent regressions. Original evidence retained.
