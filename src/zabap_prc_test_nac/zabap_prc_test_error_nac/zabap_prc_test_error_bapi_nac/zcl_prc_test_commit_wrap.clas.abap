"! <p class="shorttext synchronized">PRC Test: C1 wrapper for commits outside ABAP Cloud</p>
"!
"! Statements and function modules that commit and are not allowed in ABAP
"! Cloud. Called by the transition of ZCL_PRC_TEST_COMMIT_PROC.
CLASS zcl_prc_test_commit_wrap DEFINITION
  PUBLIC
  FINAL
  CREATE PRIVATE.

  PUBLIC SECTION.
    "! BAPI_TRANSACTION_COMMIT with WAIT.
    CLASS-METHODS bapi_transaction_commit.
    "! Database commit without the end of the SAP LUW (DB_COMMIT).
    CLASS-METHODS database_commit.
    "! Database commit by a synchronous RFC to the own system.
    CLASS-METHODS remote_call.

  PROTECTED SECTION.
  PRIVATE SECTION.
ENDCLASS.



CLASS zcl_prc_test_commit_wrap IMPLEMENTATION.

  METHOD bapi_transaction_commit.
    CALL FUNCTION 'BAPI_TRANSACTION_COMMIT'
      EXPORTING wait = abap_true.
  ENDMETHOD.


  METHOD database_commit.
    CALL FUNCTION 'DB_COMMIT'.
  ENDMETHOD.


  METHOD remote_call.
    CALL FUNCTION 'RFC_PING' DESTINATION 'NONE'
      EXCEPTIONS OTHERS = 1 ##FM_SUBRC_OK.
  ENDMETHOD.

ENDCLASS.
