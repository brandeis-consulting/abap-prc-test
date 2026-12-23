"! Restricts the authorizations of the current user in the test session
CLASS lcl_auth DEFINITION FINAL FOR TESTING.
  PUBLIC SECTION.
    CLASS-METHODS restrict IMPORTING i_value TYPE csequence i_activity TYPE csequence.
    CLASS-METHODS reset.
ENDCLASS.

CLASS lcl_auth IMPLEMENTATION.
  METHOD restrict.
    DATA(authorization) = VALUE cl_aunit_auth_check_types_def=>authorization(
        ( fieldname = 'ZPRCNAME' fieldvalues = VALUE #( ( lower_value = i_value ) ) )
        ( fieldname = 'ACTVT'    fieldvalues = VALUE #( ( lower_value = i_activity ) ) ) ).
    DATA(auth_objset) = cl_aunit_authority_check=>create_auth_object_set(
        VALUE #( ( role_authorizations = VALUE #( ( object = 'ZPRC_PROC' authorizations = VALUE #( ( authorization ) ) ) )
                   users               = VALUE #( ( sy-uname ) ) ) ) ).
    TRY.
        cl_aunit_authority_check=>get_controller( )->restrict_authorizations_to( auth_objset ).
      CATCH cx_abap_auth_check_exception INTO DATA(error).
        cl_abap_unit_assert=>fail( msg = |Restricting authorizations failed: { error->get_text( ) }| ).
    ENDTRY.
  ENDMETHOD.

  METHOD reset.
    cl_aunit_authority_check=>get_controller( )->reset( ).
  ENDMETHOD.
ENDCLASS.


"! Two objects failing with the same error form one message group.
"! Nothing of the resume is committed.
CLASS ltc_message_group DEFINITION FINAL
  FOR TESTING RISK LEVEL HARMLESS DURATION MEDIUM.

  PRIVATE SECTION.
    DATA fixture TYPE REF TO zcl_prc_test_proc_fixture.
    DATA group   TYPE STRUCTURE FOR KEY OF zr_prc_messagetp.

    METHODS setup.
    METHODS teardown.

    METHODS group_counts_objects     FOR TESTING.
    METHODS group_remains_without_objects FOR TESTING.
    METHODS resume_resets_retry      FOR TESTING.
    METHODS resume_unauthorized      FOR TESTING.
    METHODS permission_from_objects  FOR TESTING.
ENDCLASS.


CLASS ltc_message_group IMPLEMENTATION.

  METHOD setup.
    zcl_prc_test_proc_fixture=>delete_own_data( ).
    fixture = NEW #( ).
    fixture->insert_given( VALUE #(
        objects = VALUE #( ( ref = 'O1' state = 'START' step_total = 3 payload = `{"START":{"FAIL":"X"}}` )
                           ( ref = 'O2' state = 'START' step_total = 3 payload = `{"START":{"FAIL":"X"}}` ) ) ) ).
    fixture->run( ).

    SELECT SINGLE * FROM zr_prc_messagetp WITH PRIVILEGED ACCESS
      WHERE ProcessName = @zcl_prc_test_proc_fixture=>co_process_name
      INTO @DATA(row).
    group = CORRESPONDING #( row ).
  ENDMETHOD.


  METHOD teardown.
    ROLLBACK ENTITIES.
    lcl_auth=>reset( ).
    zcl_prc_test_proc_fixture=>delete_own_data( ).
  ENDMETHOD.


  METHOD group_counts_objects.
    SELECT ProcessName, MessageSeverity, AffectedObjectCount, HasAffectedObjects
      FROM zr_prc_messagetp WITH PRIVILEGED ACCESS
      WHERE ProcessName = @zcl_prc_test_proc_fixture=>co_process_name
      INTO TABLE @DATA(groups).

    cl_abap_unit_assert=>assert_equals( act = lines( groups ) exp = 1 msg = 'Same error, one group' ).
    cl_abap_unit_assert=>assert_equals( act = groups[ 1 ]-AffectedObjectCount exp = 2 ).
    cl_abap_unit_assert=>assert_equals( act = groups[ 1 ]-MessageSeverity exp = 'E' ).
    cl_abap_unit_assert=>assert_equals( act = groups[ 1 ]-HasAffectedObjects exp = abap_true ).
  ENDMETHOD.


  METHOD group_remains_without_objects.
    " As after a resume: the error is no longer the header of the latest step of any
    " object. The group must stay readable (the event side effect re-reads it), with 0.
    DATA lv_other_step TYPE sysuuid_x16.
    lv_other_step = fixture->uuid( `OTHER_STEP` ).
    DATA(lv_o1) = fixture->uuid( `O1` ).
    DATA(lv_o2) = fixture->uuid( `O2` ).
    UPDATE zprc_proc_object SET latest_step_uuid = @lv_other_step
      WHERE uuid = @lv_o1 OR uuid = @lv_o2.

    SELECT AffectedObjectCount, HasAffectedObjects
      FROM zr_prc_messagetp WITH PRIVILEGED ACCESS
      WHERE ProcessName = @zcl_prc_test_proc_fixture=>co_process_name
      INTO TABLE @DATA(groups).

    cl_abap_unit_assert=>assert_equals( act = lines( groups ) exp = 1 msg = 'Group must not vanish' ).
    cl_abap_unit_assert=>assert_equals( act = groups[ 1 ]-AffectedObjectCount exp = 0 ).
    cl_abap_unit_assert=>assert_initial( act = groups[ 1 ]-HasAffectedObjects msg = 'Hidden by the default filter' ).
  ENDMETHOD.


  METHOD resume_resets_retry.
    MODIFY ENTITIES OF zr_prc_messagetp
           ENTITY Message
           EXECUTE resumeProcessing FROM VALUE #( ( %key = group ) )
           FAILED DATA(failed)
           REPORTED DATA(reported) ##NEEDED.
    cl_abap_unit_assert=>assert_initial( act = failed msg = 'Resume of the group must succeed' ).

    READ ENTITIES OF zr_prc_processedobjecttp
         ENTITY ProcessedObject FIELDS ( RetryCount )
         WITH VALUE #( ( UUID = fixture->uuid( `O1` ) ) ( UUID = fixture->uuid( `O2` ) ) )
         RESULT DATA(objects).
    cl_abap_unit_assert=>assert_equals( act = lines( objects ) exp = 2 ).
    LOOP AT objects INTO DATA(object).
      cl_abap_unit_assert=>assert_equals( act = object-RetryCount exp = 0 msg = 'Every object of the group resumed' ).
    ENDLOOP.
  ENDMETHOD.


  METHOD resume_unauthorized.
    " Display (03) of the process, but no resume (16)
    lcl_auth=>restrict( i_value = zcl_prc_test_proc_fixture=>co_process_name i_activity = '03' ).

    MODIFY ENTITIES OF zr_prc_messagetp
           ENTITY Message
           EXECUTE resumeProcessing FROM VALUE #( ( %key = group ) )
           FAILED DATA(failed)
           REPORTED DATA(reported) ##NEEDED.

    cl_abap_unit_assert=>assert_not_initial( act = failed-message msg = 'Resume must fail without ZPRC_PROC 16' ).
  ENDMETHOD.


  METHOD permission_from_objects.
    " Display (03) of the process, but no resume (16)
    lcl_auth=>restrict( i_value = zcl_prc_test_proc_fixture=>co_process_name i_activity = '03' ).

    GET PERMISSIONS ONLY INSTANCE AUTHORIZATION ENTITY zr_prc_messagetp
        FROM VALUE #( ( %key = group ) )
        REQUEST VALUE #( %action-resumeProcessing = if_abap_behv=>mk-on )
        RESULT DATA(permissions)
        FAILED DATA(failed) ##NEEDED
        REPORTED DATA(reported) ##NEEDED.

    " GET PERMISSIONS answers with perm-o-*, not with auth-*
    cl_abap_unit_assert=>assert_equals( act = permissions-instances[ 1 ]-%action-resumeProcessing
                                        exp = if_abap_behv=>perm-o-unauthorized
                                        msg = 'Group permission comes from its objects' ).
  ENDMETHOD.

ENDCLASS.


"! Every current error of an object is in a group of its own, the failure message as well.
"! Current = message of the latest step.
CLASS ltc_all_errors DEFINITION FINAL
  FOR TESTING RISK LEVEL HARMLESS DURATION MEDIUM.

  PRIVATE SECTION.
    TYPES tt_group_keys TYPE TABLE FOR ACTION IMPORT zr_prc_messagetp~resumeProcessing.

    CONSTANTS co_error_a  TYPE symsgv VALUE 'ERROR_A'.
    CONSTANTS co_error_b  TYPE symsgv VALUE 'ERROR_B'.
    CONSTANTS co_a_and_b  TYPE string
      VALUE `{"START":{"BAPI_MESSAGES":[{"TYPE":"E","V1":"ERROR_A"},{"TYPE":"E","V1":"ERROR_B"}]}}`.
    CONSTANTS co_only_b   TYPE string VALUE `{"START":{"BAPI_MESSAGES":[{"TYPE":"E","V1":"ERROR_B"}]}}`.
    CONSTANTS co_b_twice  TYPE string
      VALUE `{"START":{"BAPI_MESSAGES":[{"TYPE":"E","V1":"ERROR_B"},{"TYPE":"E","V1":"ERROR_B"}]}}`.
    CONSTANTS co_abstract TYPE string
      VALUE `{"START":{"BAPI_MESSAGES":[{"TYPE":"E","V1":"ERROR_A"}],"FAILURE_HEADER":"X"}}`.
    CONSTANTS co_warning  TYPE string
      VALUE `{"START":{"BAPI_MESSAGES":[{"TYPE":"W","V1":"ERROR_A"},{"TYPE":"E","V1":"ERROR_B"}]}}`.

    DATA fixture TYPE REF TO zcl_prc_test_proc_fixture.

    METHODS setup.
    METHODS teardown.

    METHODS process IMPORTING i_payload_1 TYPE string
                              i_payload_2 TYPE string OPTIONAL.
    METHODS process_again IMPORTING i_payload TYPE string.
    "! Objects of the group of an error ZPRC_TEST_PROC/001 with the variable
    METHODS object_count IMPORTING i_variable     TYPE symsgv
                         RETURNING VALUE(r_count) TYPE i.
    METHODS error_groups RETURNING VALUE(r_count) TYPE i.

    METHODS object_in_two_groups      FOR TESTING.
    METHODS shared_error_one_group    FOR TESTING.
    METHODS failure_message_and_cause FOR TESTING.
    METHODS same_error_counts_once    FOR TESTING.
    METHODS warning_is_no_group       FOR TESTING.
    METHODS objects_of_each_group     FOR TESTING.
    METHODS only_errors_of_last_step  FOR TESTING.
    METHODS no_error_after_success    FOR TESTING.
    METHODS resume_two_groups         FOR TESTING.
ENDCLASS.


CLASS ltc_all_errors IMPLEMENTATION.

  METHOD setup.
    zcl_prc_test_proc_fixture=>delete_own_data( ).
    fixture = NEW #( ).
  ENDMETHOD.


  METHOD teardown.
    ROLLBACK ENTITIES.
    zcl_prc_test_proc_fixture=>delete_own_data( ).
  ENDMETHOD.


  METHOD process.
    DATA given TYPE zcl_prc_test_proc_fixture=>ty_data.
    INSERT VALUE #( ref = `O1` state = 'START' step_total = 3 payload = i_payload_1 ) INTO TABLE given-objects.
    IF i_payload_2 IS NOT INITIAL.
      INSERT VALUE #( ref = `O2` state = 'START' step_total = 3 payload = i_payload_2 ) INTO TABLE given-objects.
    ENDIF.
    fixture->insert_given( given ).
    fixture->run( ).
  ENDMETHOD.


  METHOD process_again.
    DATA(uuid) = fixture->uuid( `O1` ).
    UPDATE zprc_proc_object SET payload_json = @i_payload WHERE uuid = @uuid.
    COMMIT WORK.
    fixture->run( i_ignore_restart = abap_true ).
  ENDMETHOD.


  METHOD object_count.
    SELECT AffectedObjectCount FROM zr_prc_messagetp WITH PRIVILEGED ACCESS
      WHERE ProcessName      = @zcl_prc_test_proc_fixture=>co_process_name
        AND MessageClass     = 'ZPRC_TEST_PROC'
        AND MessageNumber    = '001'
        AND MessageSeverity  = 'E'
        AND MessageVariable1 = @i_variable
      INTO TABLE @DATA(counts).
    cl_abap_unit_assert=>assert_equals( act = lines( counts ) exp = 1 msg = |One group for { i_variable }| ).
    r_count = counts[ 1 ]-AffectedObjectCount.
  ENDMETHOD.


  METHOD error_groups.
    SELECT COUNT(*) FROM zr_prc_messagetp WITH PRIVILEGED ACCESS
      WHERE ProcessName     = @zcl_prc_test_proc_fixture=>co_process_name
        AND MessageSeverity = 'E'
        AND AffectedObjectCount > 0
      INTO @r_count.
  ENDMETHOD.


  METHOD object_in_two_groups.
    process( co_a_and_b ).

    cl_abap_unit_assert=>assert_equals( act = object_count( co_error_a ) exp = 1 ).
    cl_abap_unit_assert=>assert_equals( act = object_count( co_error_b ) exp = 1 ).
    cl_abap_unit_assert=>assert_equals( act = error_groups( ) exp = 2 msg = 'No other group' ).
  ENDMETHOD.


  METHOD shared_error_one_group.
    process( i_payload_1 = co_a_and_b i_payload_2 = co_only_b ).

    cl_abap_unit_assert=>assert_equals( act = object_count( co_error_a ) exp = 1 ).
    cl_abap_unit_assert=>assert_equals( act = object_count( co_error_b ) exp = 2 ).
  ENDMETHOD.


  METHOD failure_message_and_cause.
    process( co_abstract ).

    cl_abap_unit_assert=>assert_equals( act = object_count( co_error_a ) exp = 1 msg = 'Cause' ).
    SELECT AffectedObjectCount FROM zr_prc_messagetp WITH PRIVILEGED ACCESS
      WHERE ProcessName   = @zcl_prc_test_proc_fixture=>co_process_name
        AND MessageClass  = 'ZPRC_TEST_PROC'
        AND MessageNumber = '003'
      INTO TABLE @DATA(counts).
    cl_abap_unit_assert=>assert_equals( act = lines( counts ) exp = 1 msg = 'Failure message' ).
    cl_abap_unit_assert=>assert_equals( act = counts[ 1 ]-AffectedObjectCount exp = 1 ).
  ENDMETHOD.


  METHOD same_error_counts_once.
    process( co_b_twice ).

    cl_abap_unit_assert=>assert_equals( act = object_count( co_error_b ) exp = 1 msg = 'Objects, not messages' ).
  ENDMETHOD.


  METHOD warning_is_no_group.
    process( co_warning ).

    SELECT COUNT(*) FROM zr_prc_messagetp WITH PRIVILEGED ACCESS
      WHERE ProcessName     = @zcl_prc_test_proc_fixture=>co_process_name
        AND MessageSeverity = 'W'
      INTO @DATA(warnings).
    cl_abap_unit_assert=>assert_equals( act = warnings exp = 0 msg = 'Other types only as header' ).
    cl_abap_unit_assert=>assert_equals( act = object_count( co_error_b ) exp = 1 ).
  ENDMETHOD.


  METHOD objects_of_each_group.
    process( i_payload_1 = co_a_and_b i_payload_2 = co_only_b ).

    SELECT MessageVariable1, ProcessedObjectUUID FROM zr_prc_objectformessagetp WITH PRIVILEGED ACCESS
      WHERE ProcessName = @zcl_prc_test_proc_fixture=>co_process_name
      INTO TABLE @DATA(objects).
    cl_abap_unit_assert=>assert_equals( act = lines( objects ) exp = 3 msg = 'One row per object and error' ).
    DATA(o1) = fixture->uuid( `O1` ).
    DATA(o2) = fixture->uuid( `O2` ).
    cl_abap_unit_assert=>assert_true( xsdbool( line_exists( objects[ MessageVariable1    = co_error_a
                                                                     ProcessedObjectUUID = o1 ] ) ) ).
    cl_abap_unit_assert=>assert_true( xsdbool( line_exists( objects[ MessageVariable1    = co_error_b
                                                                     ProcessedObjectUUID = o1 ] ) ) ).
    cl_abap_unit_assert=>assert_true( xsdbool( line_exists( objects[ MessageVariable1    = co_error_b
                                                                     ProcessedObjectUUID = o2 ] ) ) ).
  ENDMETHOD.


  METHOD only_errors_of_last_step.
    process( co_a_and_b ).
    process_again( co_only_b ).

    cl_abap_unit_assert=>assert_equals( act = object_count( co_error_a ) exp = 0 msg = 'Solved error' ).
    cl_abap_unit_assert=>assert_equals( act = object_count( co_error_b ) exp = 1 msg = 'Remaining error' ).
  ENDMETHOD.


  METHOD no_error_after_success.
    process( co_a_and_b ).
    process_again( `{}` ).

    cl_abap_unit_assert=>assert_equals( act = object_count( co_error_a ) exp = 0 ).
    cl_abap_unit_assert=>assert_equals( act = object_count( co_error_b ) exp = 0 ).
    cl_abap_unit_assert=>assert_equals( act = error_groups( ) exp = 0 msg = 'No current error' ).
  ENDMETHOD.


  METHOD resume_two_groups.
    process( i_payload_1 = co_a_and_b i_payload_2 = co_only_b ).

    SELECT * FROM zr_prc_messagetp WITH PRIVILEGED ACCESS
      WHERE ProcessName     = @zcl_prc_test_proc_fixture=>co_process_name
        AND MessageSeverity = 'E'
      INTO TABLE @DATA(groups).
    cl_abap_unit_assert=>assert_equals( act = lines( groups ) exp = 2 msg = 'Both errors selected' ).

    " The same object twice in one EXECUTE would be resumed twice
    MODIFY ENTITIES OF zr_prc_messagetp
           ENTITY Message
           EXECUTE resumeProcessing FROM CORRESPONDING tt_group_keys( groups )
           FAILED DATA(failed)
           REPORTED DATA(reported).
    cl_abap_unit_assert=>assert_initial( act = failed msg = 'Object of both groups resumed once' ).
    cl_abap_unit_assert=>assert_initial( act = reported-message msg = 'No object left out' ).

    READ ENTITIES OF zr_prc_processedobjecttp
         ENTITY ProcessedObject FIELDS ( RetryCount RetryDateTime )
         WITH VALUE #( ( UUID = fixture->uuid( `O1` ) ) ( UUID = fixture->uuid( `O2` ) ) )
         RESULT DATA(objects).
    cl_abap_unit_assert=>assert_equals( act = lines( objects ) exp = 2 ).
    LOOP AT objects INTO DATA(object).
      cl_abap_unit_assert=>assert_initial( act = object-RetryDateTime msg = 'Every object of the groups resumed' ).
    ENDLOOP.
  ENDMETHOD.

ENDCLASS.


"! Types of the affected objects as the service sees them. The view reads aggregates, which
"! have no data element of their own: a timestamp without one reaches the app as a number.
CLASS ltc_affected_object_types DEFINITION FINAL
  FOR TESTING RISK LEVEL HARMLESS DURATION SHORT.

  PRIVATE SECTION.
    METHODS created_at_is_timestamp FOR TESTING.
    METHODS created_by_is_user      FOR TESTING.
ENDCLASS.


CLASS ltc_affected_object_types IMPLEMENTATION.

  METHOD created_at_is_timestamp.
    DATA affected_object TYPE zc_prc_objectformessagetp.
    cl_abap_unit_assert=>assert_equals(
        act = cl_abap_typedescr=>describe_by_data( affected_object-StepCreatedAt )->get_relative_name( )
        exp = 'ABP_CREATION_TSTMPL'
        msg = 'Data element of Created At' ).
  ENDMETHOD.


  METHOD created_by_is_user.
    DATA affected_object TYPE zc_prc_objectformessagetp.
    cl_abap_unit_assert=>assert_equals(
        act = cl_abap_typedescr=>describe_by_data( affected_object-StepCreatedBy )->get_relative_name( )
        exp = 'ABP_CREATION_USER'
        msg = 'Data element of Created By' ).
  ENDMETHOD.

ENDCLASS.


"! Changed event of a message group: the buffer of triggerChangedEvent is cleared by
"! CLEANUP, so nothing of a rolled-back LUW reaches the next save in the same session
CLASS ltc_message_event DEFINITION FINAL
  FOR TESTING RISK LEVEL HARMLESS DURATION MEDIUM.

  PRIVATE SECTION.
    CLASS-DATA environment TYPE REF TO if_rap_event_test_environment.
    DATA group TYPE STRUCTURE FOR KEY OF zr_prc_messagetp.

    CLASS-METHODS class_setup.
    CLASS-METHODS class_teardown.
    METHODS setup.
    METHODS teardown.

    METHODS trigger_event.
    METHODS raised_count RETURNING VALUE(r_count) TYPE i.

    METHODS group_event_once FOR TESTING.
ENDCLASS.


CLASS ltc_message_event IMPLEMENTATION.

  METHOD class_setup.
    TRY.
        environment = cl_rap_event_test_environment=>create(
            VALUE #( ( entity_name = 'ZR_PRC_MESSAGETP' event_name = 'ZZ_MESSAGECHANGED' ) ) ).
      CATCH cx_root.
        " extension ZABAP_PRC_EVENTS_SE_2025 not installed (CX_RAP_EVENT_DOUBLE_FAILURE,
        " not released on 2023) - setup skips the test
        CLEAR environment.
    ENDTRY.
  ENDMETHOD.


  METHOD class_teardown.
    IF environment IS BOUND.
      environment->destroy( ).
    ENDIF.
  ENDMETHOD.


  METHOD setup.
    IF environment IS NOT BOUND.
      cl_abap_unit_assert=>skip( msg = 'Events only with ZABAP_PRC_EVENTS_SE_2025 (2025 and newer)' ).
    ENDIF.
    zcl_prc_test_proc_fixture=>delete_own_data( ).
    DATA(fixture) = NEW zcl_prc_test_proc_fixture( ).
    fixture->insert_given( VALUE #(
        objects = VALUE #( ( ref = 'O1' state = 'START' step_total = 3 payload = `{"START":{"FAIL":"X"}}` ) ) ) ).
    fixture->run( ).

    SELECT SINGLE * FROM zr_prc_messagetp WITH PRIVILEGED ACCESS
      WHERE ProcessName = @zcl_prc_test_proc_fixture=>co_process_name
      INTO @DATA(row).
    group = CORRESPONDING #( row ).
    " The processing raised events of its own - collect only the events of the test
    environment->clear( ).
  ENDMETHOD.


  METHOD teardown.
    ROLLBACK ENTITIES.
    zcl_prc_test_proc_fixture=>delete_own_data( ).
  ENDMETHOD.


  METHOD trigger_event.
    MODIFY ENTITIES OF zr_prc_messagetp
           ENTITY Message
           EXECUTE triggerChangedEvent FROM VALUE #( ( %key = group ) )
           FAILED DATA(failed).
    cl_abap_unit_assert=>assert_initial( act = failed msg = 'Event triggered' ).
  ENDMETHOD.


  METHOD raised_count.
    FIELD-SYMBOLS <payload> TYPE ANY TABLE.

    DATA(double) = environment->get_event( entity_name = 'ZR_PRC_MESSAGETP' event_name = 'ZZ_MESSAGECHANGED' ).
    IF double IS NOT BOUND.
      RETURN.
    ENDIF.
    DATA(payload) = double->get_payload( ).
    IF payload IS NOT BOUND.
      RETURN.
    ENDIF.
    ASSIGN payload->* TO <payload>.
    IF sy-subrc = 0.
      r_count = lines( <payload> ).
    ENDIF.
  ENDMETHOD.


  METHOD group_event_once.
    trigger_event( ).
    ROLLBACK ENTITIES.
    trigger_event( ).
    COMMIT ENTITIES.

    cl_abap_unit_assert=>assert_equals( act = raised_count( ) exp = 1
                                        msg = 'One event - nothing of the rolled-back LUW' ).
  ENDMETHOD.

ENDCLASS.
