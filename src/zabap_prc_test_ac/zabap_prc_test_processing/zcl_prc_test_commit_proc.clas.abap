"! <p class="shorttext synchronized">PRC Test: Process with a commit in the transition</p>
"!
"! States START and FINISHED only, a simulation is allowed. The payload is a
"! JSON array with the actions of the transition (CO_ACTION), executed in the
"! order given.
CLASS zcl_prc_test_commit_proc DEFINITION
  PUBLIC
  FINAL
  CREATE PUBLIC.

  PUBLIC SECTION.
    INTERFACES zif_prc_process.

    TYPES ty_action  TYPE string.
    TYPES tt_actions TYPE STANDARD TABLE OF ty_action WITH EMPTY KEY.

    CONSTANTS co_class_name   TYPE zprc_process_impl_class VALUE 'ZCL_PRC_TEST_COMMIT_PROC'.
    CONSTANTS co_process_name TYPE zprc_process_name       VALUE 'TEST_COMMIT'.
    CONSTANTS co_marker_id    TYPE n LENGTH 10             VALUE '9999999063'.
    "! Text of the test BO instances created by RAP_CHANGE
    CONSTANTS co_rap_text     TYPE zr_prc_test_raperr-Text VALUE 'TEST_COMMIT'.

    CONSTANTS:
      BEGIN OF co_action,
        "! Business change: marker row (ZPRC_TEST_BGPF, ID CO_MARKER_ID)
        change            TYPE ty_action VALUE `CHANGE`,
        "! Change in the RAP buffer
        rap_change        TYPE ty_action VALUE `RAP_CHANGE`,
        "! COMMIT WORK
        commit_work       TYPE ty_action VALUE `COMMIT_WORK`,
        "! COMMIT WORK AND WAIT
        commit_and_wait   TYPE ty_action VALUE `COMMIT_AND_WAIT`,
        "! BAPI_TRANSACTION_COMMIT
        commit_bapi       TYPE ty_action VALUE `COMMIT_BAPI`,
        "! COMMIT ENTITIES
        commit_entities   TYPE ty_action VALUE `COMMIT_ENTITIES`,
        "! COMMIT ENTITIES IN SIMULATION MODE
        commit_simulation TYPE ty_action VALUE `COMMIT_SIMULATION`,
        "! Function module DB_COMMIT
        database_commit   TYPE ty_action VALUE `DATABASE_COMMIT`,
        "! WAIT UP TO
        wait              TYPE ty_action VALUE `WAIT`,
        "! Synchronous RFC
        remote_call       TYPE ty_action VALUE `REMOTE_CALL`,
        "! ROLLBACK ENTITIES
        rollback          TYPE ty_action VALUE `ROLLBACK`,
        "! Error that does not fail the step, back to START
        finding           TYPE ty_action VALUE `FINDING`,
        "! Error that fails the step
        error             TYPE ty_action VALUE `ERROR`,
        "! Unexpected exception
        exception         TYPE ty_action VALUE `EXCEPTION`,
      END OF co_action.

    "! Payload with the actions of a transition.
    CLASS-METHODS payload IMPORTING i_actions        TYPE tt_actions
                          RETURNING VALUE(r_payload) TYPE zprc_payload_json.

    "! Actions of a payload.
    CLASS-METHODS actions IMPORTING i_payload        TYPE zprc_payload_json
                          RETURNING VALUE(r_actions) TYPE tt_actions.

  PROTECTED SECTION.
  PRIVATE SECTION.
ENDCLASS.



CLASS zcl_prc_test_commit_proc IMPLEMENTATION.

  METHOD zif_prc_process~get_process_name.
    r_process_name = co_process_name.
  ENDMETHOD.


  METHOD zif_prc_process~get_transitions.
    r_transitions = VALUE #( ( start_state = zif_prc_process~co_start
                               end_state   = zif_prc_process~co_start )
                             ( start_state = zif_prc_process~co_start
                               end_state   = zif_prc_process~co_finished ) ).
  ENDMETHOD.


  METHOD zif_prc_process~get_transition_handler.
    IF i_start_state = zif_prc_process~co_start.
      r_transition_handler = NEW lcl_transition( ).
    ENDIF.
  ENDMETHOD.


  METHOD zif_prc_process~get_url_for_processed_object.
    CLEAR r_relative_url.
  ENDMETHOD.


  METHOD zif_prc_process~supports_simulation.
    r_result = abap_true.
  ENDMETHOD.


  METHOD payload.
    r_payload = xco_cp_json=>data->from_abap( i_actions )->to_string( ).
  ENDMETHOD.


  METHOD actions.
    xco_cp_json=>data->from_string( i_payload )->write_to( REF #( r_actions ) ).
  ENDMETHOD.

ENDCLASS.
