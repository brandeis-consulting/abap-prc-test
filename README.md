# abap-prc-test

Scenario and integration tests for the [ABAP Processing Center (ABAP-PRC)](https://github.com/brandeis-consulting/abap-prc).
Real unit tests of single classes live in the local test classes of the core repository; this repository holds the
tests that need the engine, real RAP business objects, BAPIs with update tasks, bgPF, application jobs or restricted
authorizations.

Install it in a development system if you want to verify an installation or change ABAP-PRC. Not for productive
systems. The kit installs `main` – the latest release.

## Installation

Prerequisite: the core repository [abap-prc](https://github.com/brandeis-consulting/abap-prc) of the same version;
optionally the [demo repository](https://github.com/brandeis-consulting/abap-prc-demo) – tests that use the demos
are skipped without it.

Check *Tests* (and *Demos*, if you want all tests to run) when you install ABAP-PRC with the installation kit
([quickstart](https://github.com/brandeis-consulting/abap-prc#quickstart-install-abap-prc)). The kit installs
this repository into `ZABAP_PROCESSING_CENTER_TEST`. No apps; the job catalog `ZAJC_PRC_TEST_NAC_RUN_JOB` runs only
in tests.

Packages: `ZABAP_PRC_TEST_AC` (ABAP Cloud) and `ZABAP_PRC_TEST_NAC` (Standard ABAP).

## What is tested

| Area | Examples of test classes |
| --- | --- |
| Engine: selection, queue, retry, transitions, messages, payload | `ZCL_PRC_TEST_PROCESSING`, `ZCL_PRC_TEST_CORE_PATHS`, `ZCL_PRC_TEST_PROC_LOCKING` |
| Step isolation executed in the test session (makes the inner layers measurable) | `ZCL_PRC_TEST_STEP_INPROC` |
| Message handler, header rules, findings, mapping of RAP and BAPI responses | `ZCL_PRC_TEST_MSG_HDLR`, `ZCL_PRC_TEST_MSG_MAPPER` |
| Simulation | `ZCL_PRC_TEST_SIMULATION` |
| Run job, `initiateRun`, run authorization | `ZCL_PRC_TEST_RUN_JOB` |
| Run job in Standard ABAP with the real job framework | `ZCL_PRC_TEST_NAC_RUN` (`ZCL_PRC_TEST_NAC_RUN_JOB`, template `ZAJT_PRC_TEST_NAC_RUN_JOB`) |
| Scheduling via `initiateRun` (from a host app) and the API, scheduling errors | `ZCL_PRC_TEST_JOB_SCHEDULING` |
| Jobs: retry, clean-up, error mail | `ZCL_PRC_TEST_JOBS_AND_BASE`, `ZCL_PRC_TEST_CLEANUP`, `ZCL_PRC_TEST_ERROR_MAIL_JOB` |
| Notifications (format, links; nothing is ever sent) | `ZCL_PRC_TEST_NOTIFICATION`, `ZCL_PRC_TEST_NOTIF_SEND` |
| Apps: message app, app exits | `ZCL_PRC_TEST_MESSAGE_APP`, `ZCL_PRC_TEST_APP_EXITS` |
| Authorizations (access controls and business object authorizations) | `ZCL_PRC_TEST_AUTHORIZATION` |
| BAPI and update errors, aborts with and without short dump | `ZCL_PRC_TEST_BAPIERR_*` |
| RAP errors (validation, lock, late save) | `ZCL_PRC_TEST_RAPERR` |
| Processing API, bgPF | `ZCL_PRC_TEST_PROC_API`, `ZCL_PRC_TEST_BGPF_ADJNUM` |
| Process loader, events, application log, header | `ZCL_PRC_TEST_PROC_LOADER`, `ZCL_PRC_TEST_PROC_EVENT`, `ZCL_PRC_TEST_PROC_LOG`, `ZCL_PRC_TEST_PROC_HEADER` |

Test processes start with `TEST_`.

### Error scenarios

The package `ZABAP_PRC_TEST_ERROR` shows how ABAP-PRC handles errors in a step:

| Class | Scenarios |
| --- | --- |
| `ZCL_PRC_TEST_BAPIERR_` (unit tests, process `ZCL_PRC_TEST_BAPIERR_PROC`) | BAPI errors, errors in the update task, `MESSAGE A/X`, short dumps |
| `ZCL_PRC_TEST_RAPERR` (unit tests, process `ZCL_PRC_TEST_RAPERR_PROC`) | RAP business object errors: validation, lock, late save |
| `ZCL_PRC_TEST_SYNTAX_RUN` (classrun, F9) | a syntax error in a process class, tried by hand |

## Running the tests

- Run the test classes **one after another, never in parallel**: a test lock allows one test run per system;
  classes started in parallel report "Another PRC test run is active" and skip their tests.
- Tests with real application jobs wait up to 180 s – jobs start in the cycle of the job scheduler (profile parameter
  `rdisp/btctime`).
- Restrict the periodic retry job (parameter `S_PROC`) to your business processes, otherwise it processes test objects as well.
- All test classes use `RISK LEVEL HARMLESS`; tests that commit or schedule a real job clean up in `teardown`.

- Leftover test and demo data: classrun `ZCL_PRC_DELETE_TEST_DEMO_DATA` of
  [abap-prc-tools](https://github.com/brandeis-consulting/abap-prc-tools).

## License

[MIT](LICENSE)
