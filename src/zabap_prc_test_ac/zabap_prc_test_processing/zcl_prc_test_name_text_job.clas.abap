"! <p class="shorttext synchronized">PRC Test: Run job with a text</p>
"! Text of the run name; the job itself never runs.
CLASS zcl_prc_test_name_text_job DEFINITION
  PUBLIC
  FINAL
  INHERITING FROM zcl_prc_run_job
  CREATE PUBLIC.

  PUBLIC SECTION.
    CONSTANTS co_class_name       TYPE zprc_process_impl_class VALUE 'ZCL_PRC_TEST_NAME_TEXT_JOB'.
    CONSTANTS co_application_name TYPE zprc_run_app_name       VALUE 'TEST_NAME_TEXT'.
    CONSTANTS co_text             TYPE string                  VALUE `Run with a text` ##NO_TEXT.

    METHODS get_application_name_text           REDEFINITION.
    METHODS if_apj_dt_exec_object~get_parameters REDEFINITION.

  PROTECTED SECTION.
    METHODS select               REDEFINITION.
    METHODS get_process          REDEFINITION.
    METHODS get_application_name REDEFINITION.
ENDCLASS.



CLASS zcl_prc_test_name_text_job IMPLEMENTATION.

  METHOD get_application_name_text.
    r_text = co_text.
  ENDMETHOD.

  METHOD get_application_name.
    r_application_name = co_application_name.
  ENDMETHOD.

  METHOD get_process.
    r_process = VALUE #( name          = zcl_prc_test_name_text_proc=>co_process_name
                         factory_class = zcl_prc_test_name_text_proc=>co_class_name ).
  ENDMETHOD.

  METHOD select.
    CLEAR r_objects.
  ENDMETHOD.

  METHOD if_apj_dt_exec_object~get_parameters.
    CLEAR: et_parameter_def, et_parameter_val.
  ENDMETHOD.
ENDCLASS.
