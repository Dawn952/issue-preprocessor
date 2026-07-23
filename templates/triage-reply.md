<!--
  Triage reply template for automated issue preprocessing.

  Rules:
  1. Don't mention internal findings ("no similar PR found") — only mention what WAS found
  2. Don't re-ask for info the user already provided — only list missing items
  3. If NPU-level errors appear (stream/sync/acl/runtime/rt/Memcpy/MemCopy/HCCL/Alloc),
     append a PLOG request
  4. Don't restate third-party code analysis — just cite the person
  5. No unverified technical assertions — use "Please provide X so we can check Y"
     instead of "Y depends on X"
  6. Comment analysis checklist (check EVERY comment):
     □ NPU error keywords → flag "needs PLOG"
     □ PR/fix/attachment reference → flag "has PR/fix", cite in reply
     □ "works/fixed/thanks/可以了/已测试" → flag "resolved", @-mention maintainer to close
     □ Known triager has interacted (asked for info + /wait-feedback + user replied)
       → flag "already handled", slim reply (route only)
       NOTE: the "triaged" label means a maintainer assigned it to a triager —
       it does NOT mean processing is complete. Only skip when the triager has
       substantively engaged.
     □ User already provided PLOG/config → flag "info supplemented", don't re-ask
     □ Comment contains another issue URL → flag "possible duplicate", ask owner to confirm
  7. After every Automated Response, post a separate comment containing ONLY "/wait-feedback"
     to apply the wait-feedback label
  8. When closing: @-mention the maintainer who FIRST distributed this issue
     (look for "@xxx Please check this issue" / "please take a look" pattern),
     NOT the model owner. If no clear distributor found, don't suggest close —
     just wait for user response.

  The current triager list and maintainer list are read from config.json.
  The current model-owner mapping is read from config.json.
-->

**Automated Response**

Please provide: (1) the service launch command and startup parameters, (2) test scenario details (concurrency, request rate, dataset), (3) the first error / full stack trace. @{{OWNER}} please follow up.

<!--
  Chinese summary (for internal reviewer only — NOT posted to GitHub):
  Format: 已提供: [...]; 尚缺: [...]; [if NPU error] 需PLOG
-->
