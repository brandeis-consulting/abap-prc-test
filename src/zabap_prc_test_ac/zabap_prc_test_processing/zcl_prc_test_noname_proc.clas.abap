"! <p class="shorttext synchronized">PRC Test: Process class without a process name</p>
"! Does not implement the optional method GET_PROCESS_NAME on purpose: its objects are
"! created under any process name and get the warning ZPRC_PROCESS_MESSAGE/033.
"! One transition START -> FINISHED whose handler does nothing.
CLASS zcl_prc_test_noname_proc DEFINITION PUBLIC FINAL CREATE PUBLIC.
  PUBLIC SECTION.
    INTERFACES zif_prc_process.

    CONSTANTS co_class_name TYPE zprc_process_impl_class VALUE 'ZCL_PRC_TEST_NONAME_PROC'.
  PROTECTED SECTION.
  PRIVATE SECTION.
ENDCLASS.



CLASS zcl_prc_test_noname_proc IMPLEMENTATION.

  METHOD zif_prc_process~get_transitions.
    r_transitions = VALUE #( ( start_state = zif_prc_process~co_start end_state = zif_prc_process~co_finished ) ).
  ENDMETHOD.

  METHOD zif_prc_process~get_transition_handler.
    IF i_start_state = zif_prc_process~co_start.
      r_transition_handler = NEW lcl_nothing( ).
    ENDIF.
  ENDMETHOD.

  METHOD zif_prc_process~get_url_for_processed_object.
    CLEAR r_relative_url.
  ENDMETHOD.

ENDCLASS.
