# Postmortem 06: cAdvisor crash loop (lab exercise)

- **Impact:** no container metrics; the memory alert could not fire.
- **Cause:** cAdvisor 0.56.1 hit a nil pointer panic in its Docker handler on Docker 29.1.3.
- **Detection:** empty query result, then `exited (2)`.
- **Fix:** upgraded to v0.61.1; `ContainerMemoryHigh` then fired.
