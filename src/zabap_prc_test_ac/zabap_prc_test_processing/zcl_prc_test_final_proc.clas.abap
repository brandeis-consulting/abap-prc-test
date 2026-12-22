"! <p class="shorttext synchronized">PRC Test: Process that may end with an error</p>
"!
"! States START and FINISHED only: START to FINISHED with
"! ERRORS_ALLOWED, or START to START with findings. Every transition
"! writes a marker row (ZPRC_TEST_BGPF, ID CO_MARKER_ID) as business change.
"! The external ID decides the outcome by its prefix (CO_PREFIX), every
"! error has the same text, so all of them form one message group.
"!
"! WITHOUT_FLAG and FURTHER_STATE change the state graph for tests that
"! perform the step in their own session.
CLASS zcl_prc_test_final_proc DEFINITION
  PUBLIC
  FINAL
  CREATE PUBLIC.

  PUBLIC SECTION.
    INTERFACES zif_prc_process.

    CONSTANTS co_class_name   TYPE zprc_process_impl_class VALUE 'ZCL_PRC_TEST_FINAL_PROC'.
    CONSTANTS co_process_name TYPE zprc_process_name       VALUE 'TEST_FINAL_ERROR'.
    CONSTANTS co_marker_id    TYPE n LENGTH 10             VALUE '9999999048'.

    CONSTANTS:
      BEGIN OF co_prefix,
        "! Error that does not fail the step, on to FINISHED
        final   TYPE string VALUE `FINAL`,
        "! Error that fails the step
        error   TYPE string VALUE `ERROR`,
        "! Error that does not fail the step, back to START
        finding TYPE string VALUE `FINDING`,
      END OF co_prefix.

    "! START to FINISHED may not end with an error
    CLASS-DATA without_flag  TYPE abap_bool.
    "! The graph has a state besides START and FINISHED
    CLASS-DATA further_state TYPE abap_bool.

  PROTECTED SECTION.
  PRIVATE SECTION.
ENDCLASS.



CLASS zcl_prc_test_final_proc IMPLEMENTATION.

  METHOD zif_prc_process~get_process_name.
    r_process_name = co_process_name.
  ENDMETHOD.

  METHOD zif_prc_process~get_transitions.
    r_transitions = VALUE #( ( start_state    = zif_prc_process~co_start
                               end_state      = zif_prc_process~co_start )
                             ( start_state    = zif_prc_process~co_start
                               end_state      = zif_prc_process~co_finished
                               errors_allowed = xsdbool( without_flag = abap_false ) ) ).
    IF further_state = abap_true.
      INSERT VALUE #( start_state = 'A' end_state = zif_prc_process~co_finished ) INTO TABLE r_transitions.
    ENDIF.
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

ENDCLASS.
