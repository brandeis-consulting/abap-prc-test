"! Isolated step in this session (see ZCL_PRC_TEST_STEP_INPROC)
CLASS lcl_step DEFINITION FINAL FOR TESTING.
  PUBLIC SECTION.
    CLASS-METHODS run IMPORTING i_uuid         TYPE sysuuid_x16
                      RETURNING VALUE(r_state) TYPE zif_prc_processing_engine=>ty_state.
    CLASS-METHODS header IMPORTING i_state         TYPE zif_prc_processing_engine=>ty_state
                         RETURNING VALUE(r_header) TYPE symsg.
ENDCLASS.

CLASS lcl_step IMPLEMENTATION.
  METHOD run.
    SELECT SINGLE * FROM zr_prc_processedobject WITH PRIVILEGED ACCESS WHERE UUID = @i_uuid INTO @DATA(state).
    DATA(task) = NEW zcl_prc_step_8_isolation_task( i_state = state i_marker = xco_cp=>uuid( )->value ).
    task->if_abap_parallel~do( ).
    r_state = task->get_result( ).
  ENDMETHOD.

  METHOD header.
    SELECT SINGLE MessageClass, MessageNumber, MessageSeverity
      FROM zi_prc_processedmessage WITH PRIVILEGED ACCESS
      WHERE ProcessedStepUUID = @i_state-LatestStepUUID AND IsHeader = @abap_true
      INTO @DATA(message).
    r_header = VALUE #( msgid = message-MessageClass msgno = message-MessageNumber msgty = message-MessageSeverity ).
  ENDMETHOD.
ENDCLASS.


"! Retry ladder: every failure increases the counter and schedules the next retry
"! later; after the last retry no new retry time is set
CLASS ltc_retry_ladder DEFINITION FINAL FOR TESTING RISK LEVEL HARMLESS DURATION MEDIUM.
  PRIVATE SECTION.
    METHODS setup.
    METHODS teardown.
    METHODS each_failure_is_scheduled FOR TESTING.
    METHODS fail_with_count IMPORTING i_count        TYPE i
                            RETURNING VALUE(r_state) TYPE zif_prc_processing_engine=>ty_state.
ENDCLASS.

CLASS ltc_retry_ladder IMPLEMENTATION.
  METHOD setup.
    zcl_prc_test_proc_fixture=>delete_own_data( ).
  ENDMETHOD.

  METHOD teardown.
    ROLLBACK ENTITIES.
    zcl_prc_test_proc_fixture=>delete_own_data( ).
  ENDMETHOD.

  METHOD fail_with_count.
    zcl_prc_test_proc_fixture=>delete_own_data( ).
    DATA(fixture) = NEW zcl_prc_test_proc_fixture( ).
    fixture->insert_given( VALUE #(
        objects = VALUE #( ( ref = 'L1' state = 'START' step_total = 3 retry_count = i_count
                             payload = `{"START":{"FAIL":"X"}}` ) ) ) ).
    r_state = lcl_step=>run( fixture->uuid( `L1` ) ).
  ENDMETHOD.

  METHOD each_failure_is_scheduled.
    " Ladder: 5 minutes, 55 minutes, 23 hours, 6 days - then no automatic retry
    TYPES tt_delays TYPE STANDARD TABLE OF i WITH EMPTY KEY.
    DATA(delays) = VALUE tt_delays( ( 5 * 60 ) ( 55 * 60 ) ( 23 * 3600 ) ( 6 * 86400 ) ).

    LOOP AT delays INTO DATA(delay).
      DATA(count) = sy-tabix - 1.
      GET TIME STAMP FIELD DATA(before).
      DATA(state) = fail_with_count( count ).
      GET TIME STAMP FIELD DATA(after).

      cl_abap_unit_assert=>assert_equals( act = state-RetryCount exp = count + 1 msg = |Counter after failure { count + 1 }| ).
      DATA(earliest) = cl_abap_tstmp=>add( tstmp = before secs = delay ).
      DATA(latest)   = cl_abap_tstmp=>add( tstmp = after  secs = delay ).
      cl_abap_unit_assert=>assert_true( act = xsdbool( state-RetryDateTime >= earliest AND state-RetryDateTime <= latest )
                                        msg = |Retry { count + 1 } after { delay } seconds| ).
    ENDLOOP.

    " The fifth failure: marked as exhausted, no retry time - only a resume helps
    DATA(last) = fail_with_count( 4 ).
    cl_abap_unit_assert=>assert_equals( act = last-RetryCount exp = zif_prc_process=>co_max_retry ).
    cl_abap_unit_assert=>assert_initial( act = last-RetryDateTime ).
  ENDMETHOD.
ENDCLASS.


"! The job continues a run that initiateRun planned (parameter P_UUID)
CLASS lcl_plain_job DEFINITION FINAL INHERITING FROM zcl_prc_run_job FOR TESTING.
  PUBLIC SECTION.
    CONSTANTS co_ids TYPE zif_prc_run=>ty_run_parameter VALUE 'S_ID'.
    "! Process class instead of the one of the process
    DATA mv_class TYPE zprc_process_impl_class.
    METHODS if_apj_dt_exec_object~get_parameters REDEFINITION.
  PROTECTED SECTION.
    METHODS select               REDEFINITION.
    METHODS get_process          REDEFINITION.
    METHODS get_application_name REDEFINITION.
    METHODS notify_on_completion REDEFINITION.
ENDCLASS.

CLASS lcl_plain_job IMPLEMENTATION.
  METHOD if_apj_dt_exec_object~get_parameters.
    et_parameter_def = VALUE #( ( selname = co_ids kind = if_apj_dt_exec_object=>select_option
                                  datatype = 'C' length = 30 param_text = 'IDs' )
                                ( selname = zif_prc_run=>co_parameter-p_uuid kind = if_apj_dt_exec_object=>parameter
                                  datatype = 'C' length = 32 param_text = 'Run' ) ).
  ENDMETHOD.

  METHOD select.
    DATA ids TYPE RANGE OF za_prc_createprocessedobject-processedobject.
    get_range( EXPORTING i_select_options = i_select_options i_name = co_ids IMPORTING e_range = ids ).
    r_objects = VALUE #( FOR i IN ids ( id = i-low ) ).
  ENDMETHOD.

  METHOD get_process.
    r_process = VALUE #( name          = zcl_prc_test_proc_fixture=>co_process_name
                         factory_class = COND #( WHEN mv_class IS NOT INITIAL
                                                 THEN mv_class
                                                 ELSE zcl_prc_test_proc_fixture=>co_factory ) ).
  ENDMETHOD.

  METHOD get_application_name.
    r_application_name = zcl_prc_test_proc_fixture=>co_application_name.
  ENDMETHOD.

  METHOD notify_on_completion.
    r_notify = abap_false.
  ENDMETHOD.
ENDCLASS.


CLASS ltc_continue_run DEFINITION FINAL FOR TESTING RISK LEVEL HARMLESS DURATION MEDIUM.
  PRIVATE SECTION.
    DATA mv_run_uuid TYPE sysuuid_x16.
    METHODS setup.
    METHODS teardown.
    METHODS planned_run_is_continued FOR TESTING.
    METHODS unknown_run_aborts       FOR TESTING.
    METHODS other_class_aborts_run   FOR TESTING.
    METHODS class_without_name_runs  FOR TESTING.
ENDCLASS.

CLASS ltc_continue_run IMPLEMENTATION.
  METHOD setup.
    zcl_prc_test_proc_fixture=>delete_own_data( ).
    mv_run_uuid = xco_cp=>uuid( )->value.
  ENDMETHOD.

  METHOD teardown.
    ROLLBACK ENTITIES.
    zcl_prc_test_proc_fixture=>delete_own_data( ).
    DELETE FROM zprc_run_params WHERE job_uuid = @mv_run_uuid.
    DELETE FROM zprc_run        WHERE uuid     = @mv_run_uuid.
    COMMIT WORK.
  ENDMETHOD.

  METHOD planned_run_is_continued.
    " As initiateRun leaves it: planned, application name set
    INSERT zprc_run FROM @( VALUE #( uuid             = mv_run_uuid
                                     app_name         = zcl_prc_test_proc_fixture=>co_application_name
                                     execution_status = zif_prc_run=>co_execution_status-planned ) ).
    COMMIT WORK.

    TRY.
        NEW lcl_plain_job( )->if_apj_rt_exec_object~execute(
            VALUE #( ( selname = lcl_plain_job=>co_ids kind = 'S' sign = 'I' option = 'EQ' low = 'CONT1' )
                     ( selname = zif_prc_run=>co_parameter-p_uuid kind = 'P' low = CONV #( mv_run_uuid ) ) ) ).
      CATCH cx_root INTO DATA(error).
        cl_abap_unit_assert=>fail( msg = |Job failed: { error->get_text( ) }| ).
    ENDTRY.

    SELECT SINGLE execution_status, total_number FROM zprc_run WHERE uuid = @mv_run_uuid INTO @DATA(run).
    cl_abap_unit_assert=>assert_equals( act = run-execution_status exp = zif_prc_run=>co_execution_status-finished
                                        msg = 'The planned run itself was continued' ).
    cl_abap_unit_assert=>assert_equals( act = run-total_number exp = 1 ).
    SELECT COUNT(*) FROM zprc_run_params WHERE job_uuid = @mv_run_uuid INTO @DATA(parameters).
    cl_abap_unit_assert=>assert_equals( act = parameters exp = 1 msg = 'Parameters stored, P_UUID itself not' ).
  ENDMETHOD.

  METHOD unknown_run_aborts.
    TRY.
        NEW lcl_plain_job( )->if_apj_rt_exec_object~execute(
            VALUE #( ( selname = zif_prc_run=>co_parameter-p_uuid kind = 'P' low = CONV #( mv_run_uuid ) ) ) ).
        cl_abap_unit_assert=>fail( msg = 'A run that does not exist cannot be continued' ).
      CATCH cx_apj_rt_content INTO DATA(abort).
        cl_abap_unit_assert=>assert_equals( act = abort->if_t100_message~t100key-msgid exp = 'ZPRC_RUN' ).
        cl_abap_unit_assert=>assert_equals( act = abort->if_t100_message~t100key-msgno exp = '003'
                                            msg = 'Unexpected error while updating run' ).
    ENDTRY.
  ENDMETHOD.

  METHOD class_without_name_runs.
    " The class does not return its process name: the run finishes, its object has the warning
    INSERT zprc_run FROM @( VALUE #( uuid             = mv_run_uuid
                                     app_name         = zcl_prc_test_proc_fixture=>co_application_name
                                     execution_status = zif_prc_run=>co_execution_status-planned ) ).
    COMMIT WORK.

    DATA(job) = NEW lcl_plain_job( ).
    job->mv_class = zcl_prc_test_noname_proc=>co_class_name.
    TRY.
        job->if_apj_rt_exec_object~execute(
            VALUE #( ( selname = lcl_plain_job=>co_ids kind = 'S' sign = 'I' option = 'EQ' low = 'NONAME1' )
                     ( selname = zif_prc_run=>co_parameter-p_uuid kind = 'P' low = CONV #( mv_run_uuid ) ) ) ).
      CATCH cx_root INTO DATA(error).
        cl_abap_unit_assert=>fail( msg = |Job failed: { error->get_text( ) }| ).
    ENDTRY.

    SELECT SINGLE ExecutionStatus, NumberOfErrors, NumberOfSuccess, MessageSeverity
      FROM zr_prc_run WITH PRIVILEGED ACCESS
      WHERE UUID = @mv_run_uuid
      INTO @DATA(run).
    cl_abap_unit_assert=>assert_equals( act = run-ExecutionStatus exp = zif_prc_run=>co_execution_status-finished ).
    cl_abap_unit_assert=>assert_equals( act = run-NumberOfErrors  exp = 0 msg = 'A warning is no error' ).
    cl_abap_unit_assert=>assert_equals( act = run-NumberOfSuccess exp = 1 ).
    cl_abap_unit_assert=>assert_equals( act = run-MessageSeverity exp = 3 msg = 'Worst severity: success' ).

    SELECT COUNT(*) FROM zprc_proc_msg AS message
      INNER JOIN zprc_proc_object AS object ON object~uuid = message~processed_object_uuid
      WHERE object~run_uuid = @mv_run_uuid
        AND message~msgid   = 'ZPRC_PROCESS_MESSAGE'
        AND message~msgno   = '033'
      INTO @DATA(warnings).
    cl_abap_unit_assert=>assert_equals( act = warnings exp = 1 msg = 'One warning per object' ).
  ENDMETHOD.

  METHOD other_class_aborts_run.
    " The class of the job belongs to another process: no object, the reason is at the run
    INSERT zprc_run FROM @( VALUE #( uuid             = mv_run_uuid
                                     app_name         = zcl_prc_test_proc_fixture=>co_application_name
                                     execution_status = zif_prc_run=>co_execution_status-planned ) ).
    COMMIT WORK.

    DATA(job) = NEW lcl_plain_job( ).
    job->mv_class = zcl_prc_test_sim_proc=>co_class_name.
    TRY.
        job->if_apj_rt_exec_object~execute(
            VALUE #( ( selname = lcl_plain_job=>co_ids kind = 'S' sign = 'I' option = 'EQ' low = 'OTHER1' )
                     ( selname = zif_prc_run=>co_parameter-p_uuid kind = 'P' low = CONV #( mv_run_uuid ) ) ) ).
        cl_abap_unit_assert=>fail( msg = 'Class of another process accepted' ).
      CATCH cx_apj_rt_content INTO DATA(abort).
        cl_abap_unit_assert=>assert_equals( act = abort->if_t100_message~t100key-msgno exp = '032' ).
    ENDTRY.

    SELECT SINGLE execution_status, msgid, msgno FROM zprc_run WHERE uuid = @mv_run_uuid INTO @DATA(run).
    cl_abap_unit_assert=>assert_equals( act = run-execution_status exp = zif_prc_run=>co_execution_status-aborted ).
    cl_abap_unit_assert=>assert_equals( act = run-msgid exp = 'ZPRC_PROCESS_MESSAGE' ).
    cl_abap_unit_assert=>assert_equals( act = run-msgno exp = '032' msg = 'Reason at the run' ).
    SELECT COUNT(*) FROM zprc_proc_object WHERE run_uuid = @mv_run_uuid INTO @DATA(objects).
    cl_abap_unit_assert=>assert_equals( act = objects exp = 0 msg = 'No object created' ).
  ENDMETHOD.
ENDCLASS.


"! P_UUID names a run of another application: the job aborts, the run stays as it is
CLASS ltc_foreign_run DEFINITION FINAL FOR TESTING RISK LEVEL HARMLESS DURATION MEDIUM.
  PRIVATE SECTION.
    CONSTANTS co_foreign_application TYPE zprc_run_app_name VALUE 'TEST_RUN_OTHER'.

    DATA mv_run_uuid TYPE sysuuid_x16.
    METHODS setup.
    METHODS teardown.
    METHODS stays_untouched             FOR TESTING.
    METHODS untouched_without_authority FOR TESTING.
    METHODS assert_job_leaves_it_alone.
ENDCLASS.

CLASS ltc_foreign_run IMPLEMENTATION.
  METHOD setup.
    zcl_prc_test_proc_fixture=>delete_own_data( ).
    mv_run_uuid = xco_cp=>uuid( )->value.
    INSERT zprc_run FROM @( VALUE #( uuid             = mv_run_uuid
                                     app_name         = co_foreign_application
                                     execution_status = zif_prc_run=>co_execution_status-planned ) ).
    COMMIT WORK.
  ENDMETHOD.

  METHOD teardown.
    cl_aunit_authority_check=>get_controller( )->reset( ).
    ROLLBACK ENTITIES.
    zcl_prc_test_proc_fixture=>delete_own_data( ).
    DELETE FROM zprc_run_params WHERE job_uuid = @mv_run_uuid.
    DELETE FROM zprc_run        WHERE uuid     = @mv_run_uuid.
    COMMIT WORK.
  ENDMETHOD.

  METHOD stays_untouched.
    assert_job_leaves_it_alone( ).
  ENDMETHOD.

  METHOD untouched_without_authority.
    " Display (03) only: the job may not start runs of its own application either
    DATA(authorization) = VALUE cl_aunit_auth_check_types_def=>authorization(
        ( fieldname   = 'ZPRCRUNAPP'
          fieldvalues = VALUE #( ( lower_value = zcl_prc_test_proc_fixture=>co_application_name ) ) )
        ( fieldname   = 'ACTVT' fieldvalues = VALUE #( ( lower_value = '03' ) ) ) ).
    TRY.
        cl_aunit_authority_check=>get_controller( )->restrict_authorizations_to(
            cl_aunit_authority_check=>create_auth_object_set(
                VALUE #( ( role_authorizations = VALUE #( ( object         = zcl_prc_auth_run=>co_auth_object
                                                            authorizations = VALUE #( ( authorization ) ) ) )
                           users               = VALUE #( ( sy-uname ) ) ) ) ) ).
      CATCH cx_abap_auth_check_exception INTO DATA(error).
        cl_abap_unit_assert=>fail( msg = |Restricting authorizations failed: { error->get_text( ) }| ).
    ENDTRY.

    assert_job_leaves_it_alone( ).
  ENDMETHOD.

  METHOD assert_job_leaves_it_alone.
    DATA abort TYPE REF TO cx_apj_rt_content.

    SELECT SINGLE * FROM zprc_run WHERE uuid = @mv_run_uuid INTO @DATA(before).
    TRY.
        NEW lcl_plain_job( )->if_apj_rt_exec_object~execute(
            VALUE #( ( selname = lcl_plain_job=>co_ids kind = 'S' sign = 'I' option = 'EQ' low = 'FOREIGN1' )
                     ( selname = zif_prc_run=>co_parameter-p_uuid kind = 'P' low = CONV #( mv_run_uuid ) ) ) ).
      CATCH cx_apj_rt_content INTO abort ##NO_HANDLER.
        " checked below, after the run
    ENDTRY.

    SELECT SINGLE * FROM zprc_run WHERE uuid = @mv_run_uuid INTO @DATA(after).
    cl_abap_unit_assert=>assert_equals( act = after exp = before msg = 'Run of another application changed'
                                        quit = if_abap_unit_constant=>quit-no ).
    SELECT COUNT(*) FROM zprc_run_params WHERE job_uuid = @mv_run_uuid INTO @DATA(parameters).
    cl_abap_unit_assert=>assert_equals( act = parameters exp = 0 msg = 'Parameters added to the other run'
                                        quit = if_abap_unit_constant=>quit-no ).
    SELECT COUNT(*) FROM zprc_proc_object WHERE run_uuid = @mv_run_uuid INTO @DATA(objects).
    cl_abap_unit_assert=>assert_equals( act = objects exp = 0 msg = 'Objects added to the other run'
                                        quit = if_abap_unit_constant=>quit-no ).
    cl_abap_unit_assert=>assert_bound( act = abort msg = 'Job aborted' ).
    cl_abap_unit_assert=>assert_equals( act = abort->if_t100_message~t100key-msgid exp = 'ZPRC_RUN' ).
    cl_abap_unit_assert=>assert_equals( act = abort->if_t100_message~t100key-msgno exp = '015'
                                        msg = 'Run does not belong to the application' ).
  ENDMETHOD.
ENDCLASS.


"! Prepare steps of the notifications in this session, process classes, job interface
CLASS ltc_notifications DEFINITION FINAL FOR TESTING RISK LEVEL HARMLESS DURATION MEDIUM.
  PRIVATE SECTION.
    CONSTANTS co_mail TYPE string VALUE `prc-unit-test@example.com`.
    METHODS setup.
    METHODS teardown.
    METHODS error_prepare_in_session FOR TESTING.
    METHODS process_classes          FOR TESTING.
    METHODS job_interface            FOR TESTING.
    METHODS invalid_payload          FOR TESTING.
    METHODS delete_notifications.
ENDCLASS.

CLASS ltc_notifications IMPLEMENTATION.
  METHOD setup.
    zcl_prc_test_proc_fixture=>delete_own_data( ).
    delete_notifications( ).
  ENDMETHOD.

  METHOD teardown.
    ROLLBACK ENTITIES.
    zcl_prc_test_proc_fixture=>delete_own_data( ).
    delete_notifications( ).
  ENDMETHOD.

  METHOD error_prepare_in_session.
    DATA(fixture) = NEW zcl_prc_test_proc_fixture( ).
    fixture->insert_given( VALUE #(
        objects = VALUE #( ( ref = 'PREP1' state = 'START' step_total = 3 mail = co_mail payload = `{"START":{"FAIL":"X"}}` ) ) ) ).
    fixture->run( ).

    " Notification object as the job creates it, but not processed yet
    DATA(uuid) = xco_cp=>uuid( )->value.
    zcl_prc_processing_api=>get_instance( )->create( VALUE #(
        ( processName         = zcl_prc_notif_error_proc=>co_process_name
          factoryClassName    = zcl_prc_notif_error_proc=>co_class_name
          processedObject     = zcl_prc_notification=>object_id( |{ zcl_prc_test_proc_fixture=>co_process_name } / { co_mail }| )
          processedObjectUUID = uuid
          payloadJson         = zcl_prc_notification=>payload_to_json(
                                    VALUE #( process_name = zcl_prc_test_proc_fixture=>co_process_name
                                             mail_address = co_mail ) ) ) ) ).
    COMMIT WORK.

    DATA(pattern) = |{ zcl_prc_test_proc_fixture=>co_process_name } /%|.
    SELECT SINGLE UUID FROM zr_prc_processedobject WITH PRIVILEGED ACCESS
      WHERE ProcessName = @zcl_prc_notif_error_proc=>co_process_name AND ExternalProcessedObjectID LIKE @pattern
      INTO @DATA(object_uuid).

    DATA(state) = lcl_step=>run( object_uuid ).

    cl_abap_unit_assert=>assert_differs( act = state-State exp = zif_prc_process=>co_start msg = 'Mail prepared' ).
    cl_abap_unit_assert=>assert_equals( act = lcl_step=>header( state )-msgty exp = 'S'
                                        msg = 'Success header of the prepare step' ).
  ENDMETHOD.

  METHOD process_classes.
    " Notification objects have no app of their own: no link
    DATA(uuid) = xco_cp=>uuid( )->value.
    cl_abap_unit_assert=>assert_initial( NEW zcl_prc_notif_error_proc( )->zif_prc_process~get_url_for_processed_object(
                                           i_processed_object = 'X' i_processed_object_uuid = uuid ) ).
    cl_abap_unit_assert=>assert_initial( NEW zcl_prc_notif_run_proc( )->zif_prc_process~get_url_for_processed_object(
                                           i_processed_object = 'X' i_processed_object_uuid = uuid ) ).
  ENDMETHOD.

  METHOD job_interface.
    DATA definitions TYPE if_apj_dt_exec_object=>tt_templ_def.
    DATA values      TYPE if_apj_dt_exec_object=>tt_templ_val.
    DATA(job) = NEW zcl_prc_error_mail_job( ).
    job->if_apj_dt_exec_object~get_parameters( IMPORTING et_parameter_def = definitions
                                                         et_parameter_val = values ).
    cl_abap_unit_assert=>assert_true(
        xsdbool( line_exists( definitions[ selname = zcl_prc_error_mail_job=>co_parameter-process_name ] ) ) ).

    " Entry point of the application job: nothing with errors, nothing to do
    TRY.
        job->if_apj_rt_exec_object~execute(
            VALUE #( ( selname = zcl_prc_error_mail_job=>co_parameter-process_name
                       kind    = 'S'
                       sign    = 'I'
                       option  = 'EQ'
                       low     = zcl_prc_test_proc_fixture=>co_process_name ) ) ).
      CATCH cx_root INTO DATA(error).
        cl_abap_unit_assert=>fail( msg = error->get_text( ) ).
    ENDTRY.
  ENDMETHOD.

  METHOD invalid_payload.
    DATA payload TYPE zcl_prc_notification=>ty_payload.
    cl_abap_unit_assert=>assert_false( zcl_prc_notification=>payload_from_json( EXPORTING i_json    = `no json at all {`
                                                                                IMPORTING e_payload = payload ) ).
    cl_abap_unit_assert=>assert_initial( payload ).
  ENDMETHOD.

  METHOD delete_notifications.
    DATA lt_uuids TYPE RANGE OF sysuuid_x16.
    DATA(pattern) = |{ zcl_prc_test_proc_fixture=>co_process_name } /%|.
    SELECT uuid FROM zprc_proc_object
      WHERE process_name = @zcl_prc_notif_error_proc=>co_process_name AND ext_processed_object_id LIKE @pattern
      INTO TABLE @DATA(objects).
    IF objects IS INITIAL.
      RETURN.
    ENDIF.
    lt_uuids = VALUE #( FOR o IN objects ( sign = 'I' option = 'EQ' low = o-uuid ) ).
    DELETE FROM zprc_proc_msg    WHERE processed_object_uuid IN @lt_uuids.
    DELETE FROM zprc_proc_step   WHERE processed_object_uuid IN @lt_uuids.
    DELETE FROM zprc_proc_object WHERE uuid                  IN @lt_uuids.
    COMMIT WORK.
  ENDMETHOD.
ENDCLASS.


"! Smaller error branches: loader without name, create with a class that cannot be
"! loaded (precheck of the BO action)
CLASS ltc_error_branches DEFINITION FINAL FOR TESTING RISK LEVEL HARMLESS DURATION SHORT.
  PRIVATE SECTION.
    METHODS teardown.
    METHODS loader_without_name      FOR TESTING.
    METHODS create_with_broken_class FOR TESTING.
    METHODS create_with_other_class  FOR TESTING.
    METHODS create_without_name      FOR TESTING.
ENDCLASS.

CLASS ltc_error_branches IMPLEMENTATION.
  METHOD teardown.
    ROLLBACK ENTITIES.
  ENDMETHOD.

  METHOD loader_without_name.
    DATA error TYPE symsg.
    cl_abap_unit_assert=>assert_not_bound( zcl_prc_process_loader=>get_process( EXPORTING i_class_name = ``
                                                                                IMPORTING e_error      = error ) ).
    cl_abap_unit_assert=>assert_equals( act = error-msgno exp = '021' ).
  ENDMETHOD.

  METHOD create_with_broken_class.
    MODIFY ENTITIES OF zr_prc_processedobjecttp
           ENTITY ProcessedObject
           EXECUTE createProcessedObject
           FROM VALUE #( ( %cid   = 'C1'
                           %param = VALUE #( processName      = zcl_prc_test_proc_fixture=>co_process_name
                                             factoryClassName = 'ZCL_PRC_DOES_NOT_EXIST'
                                             processedObject  = 'BROKEN' ) ) )
           FAILED DATA(failed)
           REPORTED DATA(reported).

    cl_abap_unit_assert=>assert_not_initial( act = failed-processedobject msg = 'Rejected in the precheck' ).
    DATA(found) = abap_false.
    LOOP AT reported-processedobject INTO DATA(report) WHERE %msg IS BOUND.
      IF report-%msg IS INSTANCE OF if_t100_message
         AND CAST if_t100_message( report-%msg )->t100key-msgno = '021'.
        found = abap_true.
      ENDIF.
    ENDLOOP.
    cl_abap_unit_assert=>assert_true( act = found msg = 'Process class ... cannot be loaded (021)' ).
  ENDMETHOD.

  METHOD create_without_name.
    " C1: the class does not return its process name - not rejected, but a warning.
    " C2: the class returns it - no warning, although it has no constant CO_PROCESS_NAME
    MODIFY ENTITIES OF zr_prc_processedobjecttp PRIVILEGED
           ENTITY ProcessedObject
           EXECUTE createProcessedObject
           FROM VALUE #( ( %cid   = 'C1'
                           %param = VALUE #( processName      = zcl_prc_test_proc_fixture=>co_process_name
                                             factoryClassName = zcl_prc_test_noname_proc=>co_class_name
                                             processedObject  = 'NONAME' ) )
                         ( %cid   = 'C2'
                           %param = VALUE #( processName      = zcl_prc_test_proc_process=>co_name
                                             factoryClassName = zcl_prc_test_proc_process=>co_class_name
                                             processedObject  = 'WITHNAME' ) ) )
           MAPPED DATA(mapped)
           FAILED DATA(failed).
    cl_abap_unit_assert=>assert_initial( act = failed-processedobject msg = 'Not rejected' ).
    DATA(uuid)      = mapped-processedobject[ %cid = 'C1' ]-UUID.
    DATA(uuid_name) = mapped-processedobject[ %cid = 'C2' ]-UUID.
    COMMIT ENTITIES.
    cl_abap_unit_assert=>assert_subrc( msg = 'Saved' ).

    SELECT msgno, msgty, is_header FROM zprc_proc_msg
      WHERE processed_object_uuid = @uuid
      INTO TABLE @DATA(warnings).
    SELECT COUNT(*) FROM zprc_proc_object
      WHERE uuid = @uuid_name
      INTO @DATA(objects_with_name).
    SELECT COUNT(*) FROM zprc_proc_msg
      WHERE processed_object_uuid = @uuid_name AND msgno = '033'
      INTO @DATA(warnings_with_name).
    zcl_prc_test_proc_fixture=>delete_own_data( ).
    cl_abap_unit_assert=>assert_equals( act = lines( warnings ) exp = 1 msg = 'One warning per object' ).
    cl_abap_unit_assert=>assert_equals( act = warnings[ 1 ]-msgno exp = '033' ).
    cl_abap_unit_assert=>assert_equals( act = warnings[ 1 ]-msgty exp = 'W' ).
    cl_abap_unit_assert=>assert_initial( act = warnings[ 1 ]-is_header msg = 'No header' ).
    cl_abap_unit_assert=>assert_equals( act = objects_with_name exp = 1 msg = 'Object with a name saved' ).
    cl_abap_unit_assert=>assert_equals( act = warnings_with_name exp = 0 msg = 'No warning with a name' ).
  ENDMETHOD.

  METHOD create_with_other_class.
    " The class belongs to another process: a data check, also for privileged callers
    DATA create TYPE TABLE FOR ACTION IMPORT zr_prc_processedobjecttp\\ProcessedObject~createProcessedObject.
    create = VALUE #( ( %cid   = 'C1'
                        %param = VALUE #( processName      = zcl_prc_test_proc_fixture=>co_process_name
                                          factoryClassName = zcl_prc_test_sim_proc=>co_class_name
                                          processedObject  = 'OTHER' ) ) ).

    MODIFY ENTITIES OF zr_prc_processedobjecttp
           ENTITY ProcessedObject EXECUTE createProcessedObject FROM create
           FAILED DATA(failed)
           REPORTED DATA(reported).
    cl_abap_unit_assert=>assert_not_initial( act = failed-processedobject msg = 'Rejected in the precheck' ).
    cl_abap_unit_assert=>assert_equals( act = reported-processedobject[ 1 ]-%msg->if_t100_message~t100key-msgno
                                        exp = '032' ).

    MODIFY ENTITIES OF zr_prc_processedobjecttp PRIVILEGED
           ENTITY ProcessedObject EXECUTE createProcessedObject FROM create
           FAILED DATA(failed_privileged)
           REPORTED DATA(reported_privileged).
    cl_abap_unit_assert=>assert_not_initial( act = failed_privileged-processedobject msg = 'Rejected with PRIVILEGED' ).
    cl_abap_unit_assert=>assert_equals( act = reported_privileged-processedobject[ 1 ]-%msg->if_t100_message~t100key-msgno
                                        exp = '032' ).
  ENDMETHOD.
ENDCLASS.
