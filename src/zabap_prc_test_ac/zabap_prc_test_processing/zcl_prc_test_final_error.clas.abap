"! <p class="shorttext synchronized">PRC Test: Objects that end with an error</p>
"!
"! Carrier for the unit tests of ERRORS_ALLOWED (see local test classes):
"! the rule (ZCL_PRC_SIMULATION), the engine (rollback, FINISHED without
"! retry, ordinary errors and findings unchanged, queue), the test base for
"! transition handlers, the resume in the message app and the error mail.
CLASS zcl_prc_test_final_error DEFINITION
  PUBLIC
  FINAL
  CREATE PUBLIC.

  PUBLIC SECTION.
  PROTECTED SECTION.
  PRIVATE SECTION.
ENDCLASS.



CLASS zcl_prc_test_final_error IMPLEMENTATION.
ENDCLASS.
