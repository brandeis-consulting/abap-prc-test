"! Objects of ZCL_PRC_TEST_FINAL_PROC: create, process, read, delete
CLASS lcl_objects DEFINITION FINAL FOR TESTING.
  PUBLIC SECTION.
    CONSTANTS co_mail TYPE zprc_mail_address VALUE 'prc-unit-test@example.com'.

    TYPES: BEGIN OF ty_result,
             uuid           TYPE sysuuid_x16,
             state          TYPE zprc_proc_object-state,
             retry_count    TYPE zprc_proc_object-retry_count,
             retry_datetime TYPE zprc_proc_object-retry_datetime,
             header         TYPE zprc_proc_msg,
             "! Messages ZPRC_PROCESS_MESSAGE/030 "Changes of this step were rolled back"
             rollback_infos TYPE STANDARD TABLE OF zprc_proc_msg WITH EMPTY KEY,
             marker_saved   TYPE abap_bool,
           END OF ty_result.

    CLASS-METHODS delete.
    "! Creates and processes one object
    CLASS-METHODS process IMPORTING i_id             TYPE csequence
                                    i_queue_id       TYPE csequence OPTIONAL
                                    i_queue_position TYPE int8 OPTIONAL.
    CLASS-METHODS result IMPORTING i_id            TYPE csequence
                         RETURNING VALUE(r_result) TYPE ty_result.
ENDCLASS.


CLASS lcl_objects IMPLEMENTATION.

  METHOD delete.
    CLEAR: zcl_prc_test_final_proc=>without_flag,
           zcl_prc_test_final_proc=>further_state.
    zcl_prc_test_proc_fixture=>delete_own_data( zcl_prc_test_final_proc=>co_process_name ).
    DELETE FROM zprc_test_bgpf WHERE id = @zcl_prc_test_final_proc=>co_marker_id.
    COMMIT WORK.
  ENDMETHOD.


  METHOD process.
    zcl_prc_processing_api=>get_instance( )->create_and_process(
        VALUE #( ( processedObject  = i_id
                   processName      = zcl_prc_test_final_proc=>co_process_name
                   factoryClassName = zcl_prc_test_final_proc=>co_class_name
                   mailAddress      = co_mail
                   queueID          = i_queue_id
                   queuePosition    = i_queue_position ) ) ).
  ENDMETHOD.


  METHOD result.
    SELECT SINGLE uuid, state, retry_count, retry_datetime, latest_step_uuid
      FROM zprc_proc_object
      WHERE process_name            = @zcl_prc_test_final_proc=>co_process_name
        AND ext_processed_object_id = @i_id
      INTO @DATA(object).
    cl_abap_unit_assert=>assert_subrc( msg = |Object { i_id } exists| ).

    SELECT SINGLE msgty, msgid, msgno
      FROM zprc_proc_msg
      WHERE processed_step_uuid = @object-latest_step_uuid
        AND is_header           = @abap_true
      INTO CORRESPONDING FIELDS OF @r_result-header.

    SELECT msgty, msgid, msgno, is_header
      FROM zprc_proc_msg
      WHERE processed_step_uuid = @object-latest_step_uuid
        AND msgid               = 'ZPRC_PROCESS_MESSAGE'
        AND msgno               = '030'
      INTO CORRESPONDING FIELDS OF TABLE @r_result-rollback_infos.

    SELECT SINGLE @abap_true FROM zprc_test_bgpf
      WHERE id = @zcl_prc_test_final_proc=>co_marker_id
      INTO @r_result-marker_saved.

    r_result-uuid           = object-uuid.
    r_result-state          = object-state.
    r_result-retry_count    = object-retry_count.
    r_result-retry_datetime = object-retry_datetime.
  ENDMETHOD.

ENDCLASS.


"! Process double for the rule: a given graph.
CLASS lcl_process DEFINITION FINAL FOR TESTING.
  PUBLIC SECTION.
    INTERFACES zif_prc_process.
    METHODS constructor IMPORTING i_transitions TYPE zif_prc_process=>tt_transition.
  PRIVATE SECTION.
    DATA transitions TYPE zif_prc_process=>tt_transition.
ENDCLASS.

CLASS lcl_process IMPLEMENTATION.
  METHOD constructor.
    transitions = i_transitions.
  ENDMETHOD.

  METHOD zif_prc_process~get_process_name.
    r_process_name = 'PRC Test Double'.
  ENDMETHOD.

  METHOD zif_prc_process~get_transitions.
    r_transitions = transitions.
  ENDMETHOD.

  METHOD zif_prc_process~get_transition_handler.
    CLEAR r_transition_handler.
  ENDMETHOD.

  METHOD zif_prc_process~get_url_for_processed_object.
    CLEAR r_relative_url.
  ENDMETHOD.
ENDCLASS.


"! ZCL_PRC_SIMULATION=>CHECK_END_WITH_ERROR: only with the states START and FINISHED.
CLASS ltc_rule DEFINITION FINAL
  FOR TESTING RISK LEVEL HARMLESS DURATION SHORT.

  PRIVATE SECTION.
    CONSTANTS co_class TYPE zprc_process_impl_class VALUE 'LCL_PROCESS'.

    METHODS one_step_allowed          FOR TESTING.
    METHODS findings_graph_allowed    FOR TESTING.
    METHODS further_state_denied      FOR TESTING.
    METHODS without_flag_not_affected FOR TESTING.

    METHODS check IMPORTING i_transitions    TYPE zif_prc_process=>tt_transition
                  RETURNING VALUE(r_message) TYPE symsg.
ENDCLASS.


CLASS ltc_rule IMPLEMENTATION.

  METHOD check.
    r_message = zcl_prc_simulation=>check_end_with_error( i_process    = NEW lcl_process( i_transitions )
                                                          i_class_name = co_class ).
  ENDMETHOD.


  METHOD one_step_allowed.
    cl_abap_unit_assert=>assert_initial( check( VALUE #(
        ( start_state = zif_prc_process=>co_start end_state = zif_prc_process=>co_finished errors_allowed = abap_true ) ) ) ).
  ENDMETHOD.


  METHOD findings_graph_allowed.
    cl_abap_unit_assert=>assert_initial( check( VALUE #(
        ( start_state = zif_prc_process=>co_start end_state = zif_prc_process=>co_start )
        ( start_state = zif_prc_process=>co_start end_state = zif_prc_process=>co_finished errors_allowed = abap_true ) ) ) ).
  ENDMETHOD.


  METHOD further_state_denied.
    DATA(message) = check( VALUE #(
        ( start_state = zif_prc_process=>co_start end_state = 'A' )
        ( start_state = 'A'                       end_state = zif_prc_process=>co_finished errors_allowed = abap_true ) ) ).
    cl_abap_unit_assert=>assert_equals(
        act = message
        exp = VALUE symsg( msgid = 'ZPRC_PROCESS_MESSAGE' msgno = '029' msgty = 'E' msgv1 = co_class ) ).
  ENDMETHOD.


  METHOD without_flag_not_affected.
    cl_abap_unit_assert=>assert_initial( check( VALUE #(
        ( start_state = zif_prc_process=>co_start end_state = 'A' )
        ( start_state = 'A'                       end_state = zif_prc_process=>co_finished ) ) ) ).
  ENDMETHOD.

ENDCLASS.


"! Engine: the four outcomes of a process that may end with an error, and the program errors.
CLASS ltc_engine DEFINITION FINAL
  FOR TESTING RISK LEVEL HARMLESS DURATION MEDIUM.

  PRIVATE SECTION.
    METHODS setup.
    METHODS teardown.

    METHODS final_error_rolled_back  FOR TESTING.
    METHODS final_error_not_retried  FOR TESTING.
    METHODS rollback_is_told         FOR TESTING.
    METHODS no_rollback_message      FOR TESTING.
    METHODS success_saves            FOR TESTING.
    METHODS ordinary_error_retried   FOR TESTING.
    METHODS finding_saved_retried    FOR TESTING.
    METHODS queue_goes_on            FOR TESTING.
    METHODS without_flag_fails       FOR TESTING.
    METHODS further_state_not_called FOR TESTING.

    "! Performs the step of a new object FINAL1 in this session, where the static
    "! attributes of the process are effective
    METHODS perform_in_session IMPORTING i_without_flag  TYPE abap_bool DEFAULT abap_false
                                         i_further_state TYPE abap_bool DEFAULT abap_false
                               RETURNING VALUE(r_result) TYPE lcl_objects=>ty_result.
ENDCLASS.


CLASS ltc_engine IMPLEMENTATION.

  METHOD setup.
    lcl_objects=>delete( ).
  ENDMETHOD.


  METHOD teardown.
    ROLLBACK ENTITIES.
    lcl_objects=>delete( ).
  ENDMETHOD.


  METHOD final_error_rolled_back.
    lcl_objects=>process( 'FINAL1' ).

    DATA(result) = lcl_objects=>result( 'FINAL1' ).
    cl_abap_unit_assert=>assert_equals( act = result-state exp = zif_prc_process=>co_finished ).
    cl_abap_unit_assert=>assert_equals( act = result-header-msgty exp = 'E' msg = 'The error is the header' ).
    cl_abap_unit_assert=>assert_equals( act = result-header-msgid exp = 'ZPRC_TEST_PROC' ).
    cl_abap_unit_assert=>assert_equals( act = result-header-msgno exp = '004' ).
    cl_abap_unit_assert=>assert_false( act = result-marker_saved msg = 'Change of the transition rolled back' ).
  ENDMETHOD.


  METHOD final_error_not_retried.
    lcl_objects=>process( 'FINAL1' ).

    DATA(result) = lcl_objects=>result( 'FINAL1' ).
    cl_abap_unit_assert=>assert_initial( act = result-retry_count msg = 'No retry' ).
    cl_abap_unit_assert=>assert_initial( act = result-retry_datetime msg = 'No retry' ).
  ENDMETHOD.


  METHOD rollback_is_told.
    lcl_objects=>process( 'FINAL1' ).

    DATA(result) = lcl_objects=>result( 'FINAL1' ).
    cl_abap_unit_assert=>assert_equals( act = lines( result-rollback_infos ) exp = 1 msg = 'Rollback is told once' ).
    cl_abap_unit_assert=>assert_equals( act = result-rollback_infos[ 1 ]-msgty exp = 'I' ).
    cl_abap_unit_assert=>assert_initial( act = result-rollback_infos[ 1 ]-is_header msg = 'The error stays the header' ).
  ENDMETHOD.


  METHOD no_rollback_message.
    " Success and findings keep their changes; a failed step is shown as failed
    LOOP AT VALUE string_table( ( `OK1` ) ( `FINDING1` ) ( `ERROR1` ) ) INTO DATA(id).
      lcl_objects=>process( id ).
      cl_abap_unit_assert=>assert_initial( act = lcl_objects=>result( id )-rollback_infos msg = id ).
    ENDLOOP.
  ENDMETHOD.


  METHOD success_saves.
    lcl_objects=>process( 'OK1' ).

    DATA(result) = lcl_objects=>result( 'OK1' ).
    cl_abap_unit_assert=>assert_equals( act = result-state exp = zif_prc_process=>co_finished ).
    cl_abap_unit_assert=>assert_equals( act = result-header-msgty exp = 'S' ).
    cl_abap_unit_assert=>assert_true( act = result-marker_saved msg = 'Change of the transition saved' ).
  ENDMETHOD.


  METHOD ordinary_error_retried.
    lcl_objects=>process( 'ERROR1' ).

    DATA(result) = lcl_objects=>result( 'ERROR1' ).
    cl_abap_unit_assert=>assert_equals( act = result-state exp = zif_prc_process=>co_start msg = 'Failed: state unchanged' ).
    cl_abap_unit_assert=>assert_equals( act = result-retry_count exp = 1 ).
    cl_abap_unit_assert=>assert_equals( act = result-header-msgty exp = 'E' ).
    cl_abap_unit_assert=>assert_false( result-marker_saved ).
  ENDMETHOD.


  METHOD finding_saved_retried.
    lcl_objects=>process( 'FINDING1' ).

    DATA(result) = lcl_objects=>result( 'FINDING1' ).
    cl_abap_unit_assert=>assert_equals( act = result-state exp = zif_prc_process=>co_start ).
    cl_abap_unit_assert=>assert_equals( act = result-retry_count exp = 1 ).
    cl_abap_unit_assert=>assert_equals( act = result-header-msgty exp = 'E' ).
    cl_abap_unit_assert=>assert_true( act = result-marker_saved msg = 'Findings keep the changes' ).
  ENDMETHOD.


  METHOD queue_goes_on.
    lcl_objects=>process( i_id = 'FINAL1' i_queue_id = 'TEST_FINAL' i_queue_position = 1 ).
    lcl_objects=>process( i_id = 'OK2'    i_queue_id = 'TEST_FINAL' i_queue_position = 2 ).

    cl_abap_unit_assert=>assert_equals( act = lcl_objects=>result( 'OK2' )-state
                                        exp = zif_prc_process=>co_finished
                                        msg = 'A predecessor that ended with an error does not block' ).
  ENDMETHOD.


  METHOD perform_in_session.
    DATA(fixture) = NEW zcl_prc_test_proc_fixture( i_process_name = zcl_prc_test_final_proc=>co_process_name
                                                   i_factory      = zcl_prc_test_final_proc=>co_class_name ).
    fixture->insert_given( VALUE #( objects = VALUE #( ( ref = 'FINAL1' state = 'START' step_total = 1 ) ) ) ).
    DATA(uuid) = fixture->uuid( `FINAL1` ).

    SELECT SINGLE * FROM zr_prc_processedobject WITH PRIVILEGED ACCESS
      WHERE UUID = @uuid
      INTO @DATA(state).

    zcl_prc_test_final_proc=>without_flag  = i_without_flag.
    zcl_prc_test_final_proc=>further_state = i_further_state.
    DATA(task) = NEW zcl_prc_step_8_isolation_task( i_state  = state
                                                    i_marker = xco_cp=>uuid( )->value ).
    task->if_abap_parallel~do( ).

    r_result = lcl_objects=>result( 'FINAL1' ).
  ENDMETHOD.


  METHOD without_flag_fails.
    DATA(result) = perform_in_session( i_without_flag = abap_true ).

    cl_abap_unit_assert=>assert_equals( act = result-state exp = zif_prc_process=>co_start ).
    cl_abap_unit_assert=>assert_equals( act = result-retry_count exp = 1 msg = 'Step failed' ).
    cl_abap_unit_assert=>assert_equals( act = result-header-msgid exp = 'ZPRC_PROCESS_MESSAGE' ).
    cl_abap_unit_assert=>assert_equals( act = result-header-msgno exp = '024' ).
    cl_abap_unit_assert=>assert_false( result-marker_saved ).
  ENDMETHOD.


  METHOD further_state_not_called.
    DATA(result) = perform_in_session( i_further_state = abap_true ).

    cl_abap_unit_assert=>assert_equals( act = result-state exp = zif_prc_process=>co_start ).
    cl_abap_unit_assert=>assert_equals( act = result-header-msgid exp = 'ZPRC_PROCESS_MESSAGE' ).
    cl_abap_unit_assert=>assert_equals( act = result-header-msgno exp = '029' msg = 'START and FINISHED only' ).
    cl_abap_unit_assert=>assert_false( act = result-marker_saved msg = 'Transition not performed' ).
  ENDMETHOD.

ENDCLASS.


"! ZCL_PRC_TRANSITION_HANDLR_TEST knows the end with an error like the engine.
CLASS ltc_handler_base DEFINITION FINAL INHERITING FROM zcl_prc_transition_handlr_test
  FOR TESTING RISK LEVEL HARMLESS DURATION SHORT.

  PRIVATE SECTION.
    METHODS setup.
    METHODS teardown.

    METHODS ends_with_error    FOR TESTING RAISING zcx_prc_unit_of_work_failed.
    METHODS without_flag_fails FOR TESTING.
ENDCLASS.


CLASS ltc_handler_base IMPLEMENTATION.

  METHOD setup.
    initialize( i_process_class           = zcl_prc_test_final_proc=>co_class_name
                i_process_name            = zcl_prc_test_final_proc=>co_process_name
                i_processed_object_ext_id = 'FINAL1' ).
  ENDMETHOD.


  METHOD teardown.
    CLEAR zcl_prc_test_final_proc=>without_flag.
    ROLLBACK WORK.
  ENDMETHOD.


  METHOD ends_with_error.
    DATA(new_state) = perform_transition( zif_prc_process=>co_start ).

    cl_abap_unit_assert=>assert_equals( act = new_state exp = zif_prc_process=>co_finished ).
    assert_header( i_msgid = 'ZPRC_TEST_PROC' i_msgty = 'E' i_msgno = '004' ).
  ENDMETHOD.


  METHOD without_flag_fails.
    zcl_prc_test_final_proc=>without_flag = abap_true.
    TRY.
        perform_transition( zif_prc_process=>co_start ).
        cl_abap_unit_assert=>fail( 'The step has to fail' ).
      CATCH zcx_prc_unit_of_work_failed.
        assert_header( i_msgid = 'ZPRC_PROCESS_MESSAGE' i_msgty = 'E' i_msgno = '024' ).
    ENDTRY.
  ENDMETHOD.

ENDCLASS.


"! Message app: objects that ended with an error are counted, but not resumed.
CLASS ltc_message_app DEFINITION FINAL
  FOR TESTING RISK LEVEL HARMLESS DURATION MEDIUM.

  PRIVATE SECTION.
    METHODS setup.
    METHODS teardown.

    METHODS no_resume_if_all_finished FOR TESTING.
    METHODS resume_skips_finished     FOR TESTING.
    METHODS selection_skips_finished  FOR TESTING.

    TYPES ty_group_key TYPE STRUCTURE FOR KEY OF zr_prc_messagetp.

    METHODS group RETURNING VALUE(r_group) TYPE ty_group_key.
    METHODS affected_objects RETURNING VALUE(r_count) TYPE i.
    METHODS resume_enabled RETURNING VALUE(r_enabled) TYPE abap_bool.
ENDCLASS.


CLASS ltc_message_app IMPLEMENTATION.

  METHOD setup.
    lcl_objects=>delete( ).
    lcl_objects=>process( 'FINAL1' ).
  ENDMETHOD.


  METHOD teardown.
    ROLLBACK ENTITIES.
    lcl_objects=>delete( ).
  ENDMETHOD.


  METHOD group.
    SELECT SINGLE * FROM zr_prc_messagetp WITH PRIVILEGED ACCESS
      WHERE ProcessName     = @zcl_prc_test_final_proc=>co_process_name
        AND MessageSeverity = 'E'
      INTO @DATA(row).
    cl_abap_unit_assert=>assert_subrc( msg = 'Message group exists' ).
    r_group = CORRESPONDING #( row ).
  ENDMETHOD.


  METHOD affected_objects.
    SELECT SINGLE AffectedObjectCount FROM zr_prc_messagetp WITH PRIVILEGED ACCESS
      WHERE ProcessName     = @zcl_prc_test_final_proc=>co_process_name
        AND MessageSeverity = 'E'
      INTO @r_count.
  ENDMETHOD.


  METHOD selection_skips_finished.
    " Several objects selected in the object app: the finished one is refused, the other resumed
    lcl_objects=>process( 'ERROR1' ).
    DATA(finished) = lcl_objects=>result( 'FINAL1' )-uuid.
    DATA(open)     = lcl_objects=>result( 'ERROR1' )-uuid.

    MODIFY ENTITIES OF zr_prc_processedobjecttp
           ENTITY ProcessedObject
           EXECUTE resumeProcessing FROM VALUE #( ( UUID = finished ) ( UUID = open ) )
           FAILED DATA(failed).
    cl_abap_unit_assert=>assert_equals( act = lines( failed-processedobject ) exp = 1 ).
    cl_abap_unit_assert=>assert_equals( act = failed-processedobject[ 1 ]-UUID exp = finished ).
    cl_abap_unit_assert=>assert_equals( act = failed-processedobject[ 1 ]-%fail-cause
                                        exp = if_abap_behv=>cause-disabled ).

    READ ENTITIES OF zr_prc_processedobjecttp
         ENTITY ProcessedObject FIELDS ( RetryDateTime )
         WITH VALUE #( ( UUID = open ) )
         RESULT DATA(objects).
    cl_abap_unit_assert=>assert_initial( act = objects[ 1 ]-RetryDateTime msg = 'Open object resumed' ).
  ENDMETHOD.


  METHOD resume_enabled.
    GET PERMISSIONS ONLY INSTANCE FEATURES ENTITY zr_prc_messagetp
        FROM VALUE #( ( %key = group( ) ) )
        REQUEST VALUE #( %action-resumeProcessing = if_abap_behv=>mk-on )
        RESULT DATA(permissions)
        FAILED DATA(failed)
        REPORTED DATA(reported) ##NEEDED.
    cl_abap_unit_assert=>assert_initial( act = failed msg = 'Message group is found' ).
    " Enabled is the initial value; an instance without any restriction may have no row
    r_enabled = xsdbool( VALUE #( permissions-instances[ 1 ]-%action-resumeProcessing OPTIONAL ) IS INITIAL ).
  ENDMETHOD.


  METHOD no_resume_if_all_finished.
    cl_abap_unit_assert=>assert_equals( act = affected_objects( ) exp = 1 msg = 'Error is shown' ).
    cl_abap_unit_assert=>assert_false( resume_enabled( ) ).
  ENDMETHOD.


  METHOD resume_skips_finished.
    lcl_objects=>process( 'ERROR1' ).

    cl_abap_unit_assert=>assert_equals( act = affected_objects( ) exp = 2 msg = 'Same error, one group' ).
    cl_abap_unit_assert=>assert_true( resume_enabled( ) ).

    MODIFY ENTITIES OF zr_prc_messagetp
           ENTITY Message
           EXECUTE resumeProcessing FROM VALUE #( ( %key = group( ) ) )
           FAILED DATA(failed)
           REPORTED DATA(reported).
    cl_abap_unit_assert=>assert_initial( failed ).
    cl_abap_unit_assert=>assert_initial( act = reported-message
                                         msg = 'The finished object is not part of the resume, no message 020' ).

    READ ENTITIES OF zr_prc_processedobjecttp
         ENTITY ProcessedObject FIELDS ( RetryCount )
         WITH VALUE #( ( UUID = lcl_objects=>result( 'ERROR1' )-uuid ) )
         RESULT DATA(objects).
    cl_abap_unit_assert=>assert_equals( act = objects[ 1 ]-RetryCount exp = 0 msg = 'Object in START resumed' ).
  ENDMETHOD.

ENDCLASS.


"! Error mail: objects that ended with an error are not reported, neither by the job
"! nor in the list of the mail.
CLASS ltc_error_mail DEFINITION FINAL
  FOR TESTING RISK LEVEL HARMLESS DURATION MEDIUM.

  PRIVATE SECTION.
    METHODS setup.
    METHODS teardown.

    METHODS no_mail_for_final_errors  FOR TESTING.
    METHODS mail_lists_open_errors    FOR TESTING.

    METHODS run_job.
    "! Bodies of the mails for the test process
    METHODS mail_bodies RETURNING VALUE(r_bodies) TYPE string_table.
    METHODS delete_notifications.
ENDCLASS.


CLASS ltc_error_mail IMPLEMENTATION.

  METHOD setup.
    lcl_objects=>delete( ).
    delete_notifications( ).
    lcl_objects=>process( 'FINAL1' ).
  ENDMETHOD.


  METHOD teardown.
    ROLLBACK ENTITIES.
    lcl_objects=>delete( ).
    delete_notifications( ).
  ENDMETHOD.


  METHOD no_mail_for_final_errors.
    run_job( ).
    cl_abap_unit_assert=>assert_initial( mail_bodies( ) ).
  ENDMETHOD.


  METHOD mail_lists_open_errors.
    lcl_objects=>process( 'ERROR1' ).
    run_job( ).

    DATA(bodies) = mail_bodies( ).
    cl_abap_unit_assert=>assert_equals( act = lines( bodies ) exp = 1 ).
    cl_abap_unit_assert=>assert_true( act = xsdbool( bodies[ 1 ] CS 'ERROR1' ) msg = 'Open error listed' ).
    cl_abap_unit_assert=>assert_false( act = xsdbool( bodies[ 1 ] CS 'FINAL1' ) msg = 'Final error not listed' ).
  ENDMETHOD.


  METHOD run_job.
    NEW zcl_prc_error_mail_job( )->execute_synchronously(
        VALUE #( ( selname = zcl_prc_error_mail_job=>co_parameter-process_name
                   kind    = 'S'
                   sign    = 'I'
                   option  = 'EQ'
                   low     = zcl_prc_test_final_proc=>co_process_name ) ) ).
  ENDMETHOD.


  METHOD mail_bodies.
    DATA payload TYPE zcl_prc_notification=>ty_payload.
    DATA(pattern) = |{ zcl_prc_test_final_proc=>co_process_name } /%|.
    SELECT payload_json FROM zprc_proc_object
      WHERE process_name             = @zcl_prc_notif_error_proc=>co_process_name
        AND ext_processed_object_id LIKE @pattern
      INTO TABLE @DATA(notifications).
    LOOP AT notifications INTO DATA(notification).
      zcl_prc_notification=>payload_from_json( EXPORTING i_json    = notification-payload_json
                                               IMPORTING e_payload = payload ).
      APPEND payload-notification-body_html TO r_bodies.
    ENDLOOP.
  ENDMETHOD.


  METHOD delete_notifications.
    " Only the notifications of the test process
    DATA uuids TYPE RANGE OF sysuuid_x16.
    DATA(pattern) = |{ zcl_prc_test_final_proc=>co_process_name } /%|.
    SELECT uuid FROM zprc_proc_object
      WHERE process_name             = @zcl_prc_notif_error_proc=>co_process_name
        AND ext_processed_object_id LIKE @pattern
      INTO TABLE @DATA(notifications).
    IF notifications IS INITIAL.
      RETURN.
    ENDIF.
    uuids = VALUE #( FOR n IN notifications ( sign = 'I' option = 'EQ' low = n-uuid ) ).
    DELETE FROM zprc_proc_msg    WHERE processed_object_uuid IN @uuids.
    DELETE FROM zprc_proc_step   WHERE processed_object_uuid IN @uuids.
    DELETE FROM zprc_proc_object WHERE uuid                  IN @uuids.
    COMMIT WORK.
  ENDMETHOD.

ENDCLASS.
