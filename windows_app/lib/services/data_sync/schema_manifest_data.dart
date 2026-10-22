/// Generated from docs/migrations/mysql_primary_sync_v1/schema_manifest.json.
/// Do not edit by hand. Regenerate both files together.
const schemaManifestJson = r'''{
  "protocol_version": 1,
  "schema_version": 1,
  "migration_id": "mysql_primary_sync_v1",
  "business_tables": [
    {
      "name": "users",
      "replication_order": 1,
      "columns": [
        {
          "name": "id",
          "logical_type": "integer",
          "nullable": false,
          "primary_key": true,
          "sqlite_type": "INTEGER",
          "mysql_type": "int(11)"
        },
        {
          "name": "username",
          "logical_type": "text",
          "nullable": false,
          "primary_key": false,
          "sqlite_type": "TEXT",
          "mysql_type": "varchar(20)"
        },
        {
          "name": "email",
          "logical_type": "text",
          "nullable": false,
          "primary_key": false,
          "sqlite_type": "TEXT",
          "mysql_type": "varchar(120)"
        },
        {
          "name": "doctor",
          "logical_type": "text",
          "nullable": true,
          "primary_key": false,
          "sqlite_type": "TEXT",
          "mysql_type": "text"
        },
        {
          "name": "password",
          "logical_type": "text",
          "nullable": false,
          "primary_key": false,
          "sqlite_type": "TEXT",
          "mysql_type": "text"
        },
        {
          "name": "role",
          "logical_type": "text",
          "nullable": false,
          "primary_key": false,
          "sqlite_type": "TEXT",
          "mysql_type": "varchar(20)"
        },
        {
          "name": "created_at",
          "logical_type": "datetime",
          "nullable": false,
          "primary_key": false,
          "sqlite_type": "TEXT",
          "mysql_type": "datetime",
          "default_sql": "CURRENT_TIMESTAMP"
        },
        {
          "name": "updated_at",
          "logical_type": "datetime",
          "nullable": false,
          "primary_key": false,
          "sqlite_type": "TEXT",
          "mysql_type": "datetime",
          "default_sql": "CURRENT_TIMESTAMP"
        },
        {
          "name": "avatar",
          "logical_type": "text",
          "nullable": true,
          "primary_key": false,
          "sqlite_type": "TEXT",
          "mysql_type": "varchar(50)",
          "default_sql": "avatar_1"
        },
        {
          "name": "module_permissions",
          "logical_type": "json",
          "nullable": true,
          "primary_key": false,
          "sqlite_type": "TEXT",
          "mysql_type": "json"
        },
        {
          "name": "image_data",
          "logical_type": "blob",
          "nullable": true,
          "primary_key": false,
          "sqlite_type": "BLOB",
          "mysql_type": "longblob"
        }
      ],
      "foreign_keys": [],
      "indexes": [
        {
          "name": "idx_username",
          "columns": [
            "username"
          ],
          "unique": true
        },
        {
          "name": "idx_email",
          "columns": [
            "email"
          ],
          "unique": true
        }
      ]
    },
    {
      "name": "patients",
      "replication_order": 2,
      "columns": [
        {
          "name": "id",
          "logical_type": "integer",
          "nullable": false,
          "primary_key": true,
          "sqlite_type": "INTEGER",
          "mysql_type": "int(11)"
        },
        {
          "name": "medical_record_number",
          "logical_type": "integer",
          "nullable": true,
          "primary_key": false,
          "sqlite_type": "INTEGER",
          "mysql_type": "int(11)"
        },
        {
          "name": "name",
          "logical_type": "text",
          "nullable": false,
          "primary_key": false,
          "sqlite_type": "TEXT",
          "mysql_type": "varchar(100)"
        },
        {
          "name": "name_pinyin",
          "logical_type": "text",
          "nullable": true,
          "primary_key": false,
          "sqlite_type": "TEXT",
          "mysql_type": "varchar(200)"
        },
        {
          "name": "name_initials",
          "logical_type": "text",
          "nullable": true,
          "primary_key": false,
          "sqlite_type": "TEXT",
          "mysql_type": "varchar(200)"
        },
        {
          "name": "age",
          "logical_type": "integer",
          "nullable": true,
          "primary_key": false,
          "sqlite_type": "INTEGER",
          "mysql_type": "int(11)"
        },
        {
          "name": "gender",
          "logical_type": "text",
          "nullable": false,
          "primary_key": false,
          "sqlite_type": "TEXT",
          "mysql_type": "varchar(10)"
        },
        {
          "name": "phone",
          "logical_type": "text",
          "nullable": true,
          "primary_key": false,
          "sqlite_type": "TEXT",
          "mysql_type": "varchar(100)"
        },
        {
          "name": "identification_number",
          "logical_type": "text",
          "nullable": true,
          "primary_key": false,
          "sqlite_type": "TEXT",
          "mysql_type": "varchar(255)"
        },
        {
          "name": "doctor",
          "logical_type": "text",
          "nullable": true,
          "primary_key": false,
          "sqlite_type": "TEXT",
          "mysql_type": "varchar(255)"
        },
        {
          "name": "address",
          "logical_type": "text",
          "nullable": true,
          "primary_key": false,
          "sqlite_type": "TEXT",
          "mysql_type": "varchar(200)"
        },
        {
          "name": "address_pinyin",
          "logical_type": "text",
          "nullable": true,
          "primary_key": false,
          "sqlite_type": "TEXT",
          "mysql_type": "varchar(400)"
        },
        {
          "name": "first_visit_date",
          "logical_type": "datetime",
          "nullable": false,
          "primary_key": false,
          "sqlite_type": "TEXT",
          "mysql_type": "datetime"
        },
        {
          "name": "dental_condition",
          "logical_type": "text",
          "nullable": true,
          "primary_key": false,
          "sqlite_type": "TEXT",
          "mysql_type": "text"
        },
        {
          "name": "treatment_items",
          "logical_type": "text",
          "nullable": true,
          "primary_key": false,
          "sqlite_type": "TEXT",
          "mysql_type": "mediumtext"
        },
        {
          "name": "total_cost",
          "logical_type": "float",
          "nullable": true,
          "primary_key": false,
          "sqlite_type": "REAL",
          "mysql_type": "float"
        },
        {
          "name": "created_at",
          "logical_type": "datetime",
          "nullable": false,
          "primary_key": false,
          "sqlite_type": "TEXT",
          "mysql_type": "datetime",
          "default_sql": "CURRENT_TIMESTAMP"
        },
        {
          "name": "updated_at",
          "logical_type": "datetime",
          "nullable": false,
          "primary_key": false,
          "sqlite_type": "TEXT",
          "mysql_type": "datetime",
          "default_sql": "CURRENT_TIMESTAMP"
        },
        {
          "name": "medical_history",
          "logical_type": "text",
          "nullable": true,
          "primary_key": false,
          "sqlite_type": "TEXT",
          "mysql_type": "text"
        }
      ],
      "foreign_keys": [],
      "indexes": [
        {
          "name": "idx_patients_medical_record",
          "columns": [
            "medical_record_number"
          ],
          "unique": false
        },
        {
          "name": "idx_patients_name",
          "columns": [
            "name"
          ],
          "unique": false
        },
        {
          "name": "idx_patients_name_pinyin",
          "columns": [
            "name_pinyin"
          ],
          "unique": false
        }
      ]
    },
    {
      "name": "materials",
      "replication_order": 3,
      "columns": [
        {
          "name": "id",
          "logical_type": "integer",
          "nullable": false,
          "primary_key": true,
          "sqlite_type": "INTEGER",
          "mysql_type": "int(11)"
        },
        {
          "name": "material_name",
          "logical_type": "text",
          "nullable": false,
          "primary_key": false,
          "sqlite_type": "TEXT",
          "mysql_type": "varchar(255)"
        },
        {
          "name": "material_code",
          "logical_type": "text",
          "nullable": true,
          "primary_key": false,
          "sqlite_type": "TEXT",
          "mysql_type": "varchar(100)"
        },
        {
          "name": "material_type",
          "logical_type": "text",
          "nullable": false,
          "primary_key": false,
          "sqlite_type": "TEXT",
          "mysql_type": "varchar(100)",
          "default_sql": "其他"
        },
        {
          "name": "specification",
          "logical_type": "text",
          "nullable": true,
          "primary_key": false,
          "sqlite_type": "TEXT",
          "mysql_type": "text"
        },
        {
          "name": "unit",
          "logical_type": "text",
          "nullable": true,
          "primary_key": false,
          "sqlite_type": "TEXT",
          "mysql_type": "varchar(50)",
          "default_sql": "个"
        },
        {
          "name": "default_price",
          "logical_type": "decimal",
          "nullable": false,
          "primary_key": false,
          "sqlite_type": "REAL",
          "mysql_type": "decimal(10,2)",
          "scale": 2,
          "default_sql": "0.00"
        },
        {
          "name": "stock_quantity",
          "logical_type": "integer",
          "nullable": false,
          "primary_key": false,
          "sqlite_type": "INTEGER",
          "mysql_type": "int(11)",
          "default_sql": "0"
        },
        {
          "name": "min_stock",
          "logical_type": "integer",
          "nullable": false,
          "primary_key": false,
          "sqlite_type": "INTEGER",
          "mysql_type": "int(11)",
          "default_sql": "0"
        },
        {
          "name": "supplier",
          "logical_type": "text",
          "nullable": true,
          "primary_key": false,
          "sqlite_type": "TEXT",
          "mysql_type": "varchar(255)"
        },
        {
          "name": "description",
          "logical_type": "text",
          "nullable": true,
          "primary_key": false,
          "sqlite_type": "TEXT",
          "mysql_type": "text"
        },
        {
          "name": "created_at",
          "logical_type": "datetime",
          "nullable": false,
          "primary_key": false,
          "sqlite_type": "TEXT",
          "mysql_type": "datetime",
          "default_sql": "CURRENT_TIMESTAMP"
        },
        {
          "name": "updated_at",
          "logical_type": "datetime",
          "nullable": false,
          "primary_key": false,
          "sqlite_type": "TEXT",
          "mysql_type": "datetime",
          "default_sql": "CURRENT_TIMESTAMP"
        }
      ],
      "foreign_keys": [],
      "indexes": [
        {
          "name": "idx_materials_name",
          "columns": [
            "material_name"
          ],
          "unique": false
        },
        {
          "name": "idx_materials_code",
          "columns": [
            "material_code"
          ],
          "unique": false
        },
        {
          "name": "idx_materials_type",
          "columns": [
            "material_type"
          ],
          "unique": false
        }
      ]
    },
    {
      "name": "purchase_records",
      "replication_order": 4,
      "columns": [
        {
          "name": "id",
          "logical_type": "integer",
          "nullable": false,
          "primary_key": true,
          "sqlite_type": "INTEGER",
          "mysql_type": "int(11)"
        },
        {
          "name": "purchase_date",
          "logical_type": "date",
          "nullable": false,
          "primary_key": false,
          "sqlite_type": "TEXT",
          "mysql_type": "date"
        },
        {
          "name": "total_quantity",
          "logical_type": "integer",
          "nullable": false,
          "primary_key": false,
          "sqlite_type": "INTEGER",
          "mysql_type": "int(11)"
        },
        {
          "name": "total_amount",
          "logical_type": "decimal",
          "nullable": false,
          "primary_key": false,
          "sqlite_type": "REAL",
          "mysql_type": "decimal(10,2)",
          "scale": 2
        },
        {
          "name": "supplier",
          "logical_type": "text",
          "nullable": true,
          "primary_key": false,
          "sqlite_type": "TEXT",
          "mysql_type": "varchar(200)"
        },
        {
          "name": "doctor",
          "logical_type": "text",
          "nullable": true,
          "primary_key": false,
          "sqlite_type": "TEXT",
          "mysql_type": "varchar(255)"
        },
        {
          "name": "notes",
          "logical_type": "text",
          "nullable": true,
          "primary_key": false,
          "sqlite_type": "TEXT",
          "mysql_type": "text"
        },
        {
          "name": "created_at",
          "logical_type": "datetime",
          "nullable": false,
          "primary_key": false,
          "sqlite_type": "TEXT",
          "mysql_type": "datetime",
          "default_sql": "CURRENT_TIMESTAMP"
        },
        {
          "name": "updated_at",
          "logical_type": "datetime",
          "nullable": false,
          "primary_key": false,
          "sqlite_type": "TEXT",
          "mysql_type": "datetime",
          "default_sql": "CURRENT_TIMESTAMP"
        }
      ],
      "foreign_keys": [],
      "indexes": []
    },
    {
      "name": "financial_records",
      "replication_order": 5,
      "columns": [
        {
          "name": "id",
          "logical_type": "integer",
          "nullable": false,
          "primary_key": true,
          "sqlite_type": "INTEGER",
          "mysql_type": "int(11)"
        },
        {
          "name": "patient_id",
          "logical_type": "integer",
          "nullable": false,
          "primary_key": false,
          "sqlite_type": "INTEGER",
          "mysql_type": "int(11)",
          "references": "patients.id"
        },
        {
          "name": "notes",
          "logical_type": "text",
          "nullable": true,
          "primary_key": false,
          "sqlite_type": "TEXT",
          "mysql_type": "text"
        },
        {
          "name": "created_at",
          "logical_type": "datetime",
          "nullable": false,
          "primary_key": false,
          "sqlite_type": "TEXT",
          "mysql_type": "datetime",
          "default_sql": "CURRENT_TIMESTAMP"
        },
        {
          "name": "updated_at",
          "logical_type": "datetime",
          "nullable": false,
          "primary_key": false,
          "sqlite_type": "TEXT",
          "mysql_type": "datetime",
          "default_sql": "CURRENT_TIMESTAMP"
        },
        {
          "name": "total_quantity",
          "logical_type": "integer",
          "nullable": false,
          "primary_key": false,
          "sqlite_type": "INTEGER",
          "mysql_type": "int(11)",
          "default_sql": "0"
        }
      ],
      "foreign_keys": [
        {
          "columns": [
            "patient_id"
          ],
          "ref_table": "patients",
          "ref_columns": [
            "id"
          ]
        }
      ],
      "indexes": [
        {
          "name": "idx_financial_records_patient_id",
          "columns": [
            "patient_id"
          ],
          "unique": false
        }
      ]
    },
    {
      "name": "patient_materials",
      "replication_order": 6,
      "columns": [
        {
          "name": "id",
          "logical_type": "integer",
          "nullable": false,
          "primary_key": true,
          "sqlite_type": "INTEGER",
          "mysql_type": "int(11)"
        },
        {
          "name": "patient_id",
          "logical_type": "integer",
          "nullable": false,
          "primary_key": false,
          "sqlite_type": "INTEGER",
          "mysql_type": "int(11)",
          "references": "patients.id"
        },
        {
          "name": "description",
          "logical_type": "text",
          "nullable": false,
          "primary_key": false,
          "sqlite_type": "TEXT",
          "mysql_type": "text"
        },
        {
          "name": "created_at",
          "logical_type": "datetime",
          "nullable": false,
          "primary_key": false,
          "sqlite_type": "TEXT",
          "mysql_type": "datetime",
          "default_sql": "CURRENT_TIMESTAMP"
        },
        {
          "name": "updated_at",
          "logical_type": "datetime",
          "nullable": false,
          "primary_key": false,
          "sqlite_type": "TEXT",
          "mysql_type": "datetime",
          "default_sql": "CURRENT_TIMESTAMP"
        }
      ],
      "foreign_keys": [
        {
          "columns": [
            "patient_id"
          ],
          "ref_table": "patients",
          "ref_columns": [
            "id"
          ]
        }
      ],
      "indexes": [
        {
          "name": "idx_patient_materials_patient_id",
          "columns": [
            "patient_id"
          ],
          "unique": false
        }
      ]
    },
    {
      "name": "appointments",
      "replication_order": 7,
      "columns": [
        {
          "name": "id",
          "logical_type": "integer",
          "nullable": false,
          "primary_key": true,
          "sqlite_type": "INTEGER",
          "mysql_type": "int(11)"
        },
        {
          "name": "patient_id",
          "logical_type": "integer",
          "nullable": false,
          "primary_key": false,
          "sqlite_type": "INTEGER",
          "mysql_type": "int(11)",
          "references": "patients.id"
        },
        {
          "name": "appointment_date",
          "logical_type": "datetime",
          "nullable": false,
          "primary_key": false,
          "sqlite_type": "TEXT",
          "mysql_type": "datetime"
        },
        {
          "name": "appointment_time",
          "logical_type": "time",
          "nullable": false,
          "primary_key": false,
          "sqlite_type": "TEXT",
          "mysql_type": "time"
        },
        {
          "name": "status",
          "logical_type": "text",
          "nullable": false,
          "primary_key": false,
          "sqlite_type": "TEXT",
          "mysql_type": "varchar(20)",
          "default_sql": "scheduled"
        },
        {
          "name": "treatment_type",
          "logical_type": "text",
          "nullable": true,
          "primary_key": false,
          "sqlite_type": "TEXT",
          "mysql_type": "text"
        },
        {
          "name": "notes",
          "logical_type": "text",
          "nullable": true,
          "primary_key": false,
          "sqlite_type": "TEXT",
          "mysql_type": "text"
        },
        {
          "name": "cost",
          "logical_type": "float",
          "nullable": true,
          "primary_key": false,
          "sqlite_type": "REAL",
          "mysql_type": "float"
        },
        {
          "name": "created_at",
          "logical_type": "datetime",
          "nullable": false,
          "primary_key": false,
          "sqlite_type": "TEXT",
          "mysql_type": "datetime",
          "default_sql": "CURRENT_TIMESTAMP"
        },
        {
          "name": "updated_at",
          "logical_type": "datetime",
          "nullable": false,
          "primary_key": false,
          "sqlite_type": "TEXT",
          "mysql_type": "datetime",
          "default_sql": "CURRENT_TIMESTAMP"
        }
      ],
      "foreign_keys": [
        {
          "columns": [
            "patient_id"
          ],
          "ref_table": "patients",
          "ref_columns": [
            "id"
          ]
        }
      ],
      "indexes": [
        {
          "name": "idx_appointments_patient_id",
          "columns": [
            "patient_id"
          ],
          "unique": false
        },
        {
          "name": "idx_appointment_date",
          "columns": [
            "appointment_date"
          ],
          "unique": false
        },
        {
          "name": "idx_appointment_status",
          "columns": [
            "status"
          ],
          "unique": false
        }
      ]
    },
    {
      "name": "patient_medical_records",
      "replication_order": 8,
      "columns": [
        {
          "name": "id",
          "logical_type": "integer",
          "nullable": false,
          "primary_key": true,
          "sqlite_type": "INTEGER",
          "mysql_type": "int(11)"
        },
        {
          "name": "patient_id",
          "logical_type": "integer",
          "nullable": false,
          "primary_key": false,
          "sqlite_type": "INTEGER",
          "mysql_type": "int(11)",
          "references": "patients.id"
        },
        {
          "name": "record_number",
          "logical_type": "text",
          "nullable": false,
          "primary_key": false,
          "sqlite_type": "TEXT",
          "mysql_type": "varchar(50)"
        },
        {
          "name": "record_date",
          "logical_type": "datetime",
          "nullable": false,
          "primary_key": false,
          "sqlite_type": "TEXT",
          "mysql_type": "datetime"
        },
        {
          "name": "chief_complaint",
          "logical_type": "text",
          "nullable": true,
          "primary_key": false,
          "sqlite_type": "TEXT",
          "mysql_type": "text"
        },
        {
          "name": "present_illness",
          "logical_type": "text",
          "nullable": true,
          "primary_key": false,
          "sqlite_type": "TEXT",
          "mysql_type": "text"
        },
        {
          "name": "past_medical_history",
          "logical_type": "text",
          "nullable": true,
          "primary_key": false,
          "sqlite_type": "TEXT",
          "mysql_type": "text"
        },
        {
          "name": "past_dental_history",
          "logical_type": "text",
          "nullable": true,
          "primary_key": false,
          "sqlite_type": "TEXT",
          "mysql_type": "text"
        },
        {
          "name": "allergy_history",
          "logical_type": "text",
          "nullable": true,
          "primary_key": false,
          "sqlite_type": "TEXT",
          "mysql_type": "text"
        },
        {
          "name": "oral_examination",
          "logical_type": "text",
          "nullable": true,
          "primary_key": false,
          "sqlite_type": "TEXT",
          "mysql_type": "text"
        },
        {
          "name": "diagnosis",
          "logical_type": "text",
          "nullable": true,
          "primary_key": false,
          "sqlite_type": "TEXT",
          "mysql_type": "text"
        },
        {
          "name": "treatment_plan",
          "logical_type": "text",
          "nullable": true,
          "primary_key": false,
          "sqlite_type": "TEXT",
          "mysql_type": "text"
        },
        {
          "name": "notes",
          "logical_type": "text",
          "nullable": true,
          "primary_key": false,
          "sqlite_type": "TEXT",
          "mysql_type": "text"
        },
        {
          "name": "doctor_name",
          "logical_type": "text",
          "nullable": true,
          "primary_key": false,
          "sqlite_type": "TEXT",
          "mysql_type": "varchar(100)"
        },
        {
          "name": "created_by_doctor",
          "logical_type": "text",
          "nullable": true,
          "primary_key": false,
          "sqlite_type": "TEXT",
          "mysql_type": "varchar(100)"
        },
        {
          "name": "selected_dental_condition_date",
          "logical_type": "text",
          "nullable": true,
          "primary_key": false,
          "sqlite_type": "TEXT",
          "mysql_type": "varchar(50)"
        },
        {
          "name": "created_at",
          "logical_type": "datetime",
          "nullable": false,
          "primary_key": false,
          "sqlite_type": "TEXT",
          "mysql_type": "datetime",
          "default_sql": "CURRENT_TIMESTAMP"
        },
        {
          "name": "updated_at",
          "logical_type": "datetime",
          "nullable": false,
          "primary_key": false,
          "sqlite_type": "TEXT",
          "mysql_type": "datetime",
          "default_sql": "CURRENT_TIMESTAMP"
        }
      ],
      "foreign_keys": [
        {
          "columns": [
            "patient_id"
          ],
          "ref_table": "patients",
          "ref_columns": [
            "id"
          ]
        }
      ],
      "indexes": [
        {
          "name": "idx_medical_records_patient_id",
          "columns": [
            "patient_id"
          ],
          "unique": false
        },
        {
          "name": "idx_record_number",
          "columns": [
            "record_number"
          ],
          "unique": false
        },
        {
          "name": "idx_record_date",
          "columns": [
            "record_date"
          ],
          "unique": false
        }
      ]
    },
    {
      "name": "medical_record_templates",
      "replication_order": 9,
      "columns": [
        {
          "name": "id",
          "logical_type": "integer",
          "nullable": false,
          "primary_key": true,
          "sqlite_type": "INTEGER",
          "mysql_type": "int(11)"
        },
        {
          "name": "category",
          "logical_type": "text",
          "nullable": false,
          "primary_key": false,
          "sqlite_type": "TEXT",
          "mysql_type": "varchar(50)"
        },
        {
          "name": "name",
          "logical_type": "text",
          "nullable": false,
          "primary_key": false,
          "sqlite_type": "TEXT",
          "mysql_type": "varchar(100)"
        },
        {
          "name": "parent_name",
          "logical_type": "text",
          "nullable": true,
          "primary_key": false,
          "sqlite_type": "TEXT",
          "mysql_type": "varchar(100)"
        },
        {
          "name": "description",
          "logical_type": "text",
          "nullable": true,
          "primary_key": false,
          "sqlite_type": "TEXT",
          "mysql_type": "text"
        },
        {
          "name": "is_active",
          "logical_type": "integer",
          "nullable": false,
          "primary_key": false,
          "sqlite_type": "INTEGER",
          "mysql_type": "tinyint(1)",
          "default_sql": "1"
        },
        {
          "name": "sort_order",
          "logical_type": "integer",
          "nullable": false,
          "primary_key": false,
          "sqlite_type": "INTEGER",
          "mysql_type": "int(11)",
          "default_sql": "0"
        },
        {
          "name": "created_at",
          "logical_type": "datetime",
          "nullable": false,
          "primary_key": false,
          "sqlite_type": "TEXT",
          "mysql_type": "datetime",
          "default_sql": "CURRENT_TIMESTAMP"
        },
        {
          "name": "updated_at",
          "logical_type": "datetime",
          "nullable": false,
          "primary_key": false,
          "sqlite_type": "TEXT",
          "mysql_type": "datetime",
          "default_sql": "CURRENT_TIMESTAMP"
        }
      ],
      "foreign_keys": [],
      "indexes": [
        {
          "name": "idx_template_category",
          "columns": [
            "category"
          ],
          "unique": false
        },
        {
          "name": "idx_template_name",
          "columns": [
            "name"
          ],
          "unique": false
        },
        {
          "name": "idx_template_parent_name",
          "columns": [
            "parent_name"
          ],
          "unique": false
        },
        {
          "name": "idx_template_sort_order",
          "columns": [
            "sort_order"
          ],
          "unique": false
        }
      ]
    },
    {
      "name": "clinical_text_templates",
      "replication_order": 10,
      "columns": [
        {
          "name": "id",
          "logical_type": "integer",
          "nullable": false,
          "primary_key": true,
          "sqlite_type": "INTEGER",
          "mysql_type": "int(11)"
        },
        {
          "name": "template_type",
          "logical_type": "text",
          "nullable": false,
          "primary_key": false,
          "sqlite_type": "TEXT",
          "mysql_type": "varchar(16)"
        },
        {
          "name": "title",
          "logical_type": "text",
          "nullable": false,
          "primary_key": false,
          "sqlite_type": "TEXT",
          "mysql_type": "varchar(255)"
        },
        {
          "name": "content",
          "logical_type": "text",
          "nullable": false,
          "primary_key": false,
          "sqlite_type": "TEXT",
          "mysql_type": "longtext"
        },
        {
          "name": "sort_order",
          "logical_type": "integer",
          "nullable": false,
          "primary_key": false,
          "sqlite_type": "INTEGER",
          "mysql_type": "int(11)",
          "default_sql": "0"
        },
        {
          "name": "legacy_source_key",
          "logical_type": "text",
          "nullable": true,
          "primary_key": false,
          "sqlite_type": "TEXT",
          "mysql_type": "char(64)"
        },
        {
          "name": "created_at",
          "logical_type": "datetime",
          "nullable": false,
          "primary_key": false,
          "sqlite_type": "TEXT",
          "mysql_type": "datetime"
        },
        {
          "name": "updated_at",
          "logical_type": "datetime",
          "nullable": false,
          "primary_key": false,
          "sqlite_type": "TEXT",
          "mysql_type": "datetime"
        }
      ],
      "foreign_keys": [],
      "indexes": [
        {
          "name": "uk_clinical_legacy_source",
          "columns": [
            "legacy_source_key"
          ],
          "unique": true
        }
      ]
    },
    {
      "name": "purchase_items",
      "replication_order": 11,
      "columns": [
        {
          "name": "id",
          "logical_type": "integer",
          "nullable": false,
          "primary_key": true,
          "sqlite_type": "INTEGER",
          "mysql_type": "int(11)"
        },
        {
          "name": "purchase_record_id",
          "logical_type": "integer",
          "nullable": true,
          "primary_key": false,
          "sqlite_type": "INTEGER",
          "mysql_type": "int(11)",
          "references": "purchase_records.id"
        },
        {
          "name": "material_id",
          "logical_type": "integer",
          "nullable": true,
          "primary_key": false,
          "sqlite_type": "INTEGER",
          "mysql_type": "int(11)",
          "references": "materials.id"
        },
        {
          "name": "material_name",
          "logical_type": "text",
          "nullable": false,
          "primary_key": false,
          "sqlite_type": "TEXT",
          "mysql_type": "varchar(255)"
        },
        {
          "name": "quantity",
          "logical_type": "integer",
          "nullable": true,
          "primary_key": false,
          "sqlite_type": "INTEGER",
          "mysql_type": "int(11)"
        },
        {
          "name": "unit_price",
          "logical_type": "decimal",
          "nullable": false,
          "primary_key": false,
          "sqlite_type": "REAL",
          "mysql_type": "decimal(10,2)",
          "scale": 2
        },
        {
          "name": "total_price",
          "logical_type": "decimal",
          "nullable": false,
          "primary_key": false,
          "sqlite_type": "REAL",
          "mysql_type": "decimal(10,2)",
          "scale": 2
        },
        {
          "name": "unit",
          "logical_type": "text",
          "nullable": true,
          "primary_key": false,
          "sqlite_type": "TEXT",
          "mysql_type": "varchar(255)"
        },
        {
          "name": "created_at",
          "logical_type": "text",
          "nullable": false,
          "primary_key": false,
          "sqlite_type": "TEXT",
          "mysql_type": "varchar(255)"
        },
        {
          "name": "updated_at",
          "logical_type": "text",
          "nullable": false,
          "primary_key": false,
          "sqlite_type": "TEXT",
          "mysql_type": "varchar(255)"
        }
      ],
      "foreign_keys": [],
      "indexes": [
        {
          "name": "idx_purchase_items_record_id",
          "columns": [
            "purchase_record_id"
          ],
          "unique": false
        }
      ]
    },
    {
      "name": "financial_items",
      "replication_order": 12,
      "columns": [
        {
          "name": "id",
          "logical_type": "integer",
          "nullable": false,
          "primary_key": true,
          "sqlite_type": "INTEGER",
          "mysql_type": "int(11)"
        },
        {
          "name": "financial_record_id",
          "logical_type": "integer",
          "nullable": false,
          "primary_key": false,
          "sqlite_type": "INTEGER",
          "mysql_type": "int(11)",
          "references": "financial_records.id"
        },
        {
          "name": "item_name",
          "logical_type": "text",
          "nullable": false,
          "primary_key": false,
          "sqlite_type": "TEXT",
          "mysql_type": "varchar(255)"
        },
        {
          "name": "item_price",
          "logical_type": "decimal",
          "nullable": false,
          "primary_key": false,
          "sqlite_type": "REAL",
          "mysql_type": "decimal(10,2)",
          "scale": 2
        },
        {
          "name": "quantity",
          "logical_type": "integer",
          "nullable": true,
          "primary_key": false,
          "sqlite_type": "INTEGER",
          "mysql_type": "int(11)"
        },
        {
          "name": "total_price",
          "logical_type": "decimal",
          "nullable": false,
          "primary_key": false,
          "sqlite_type": "REAL",
          "mysql_type": "decimal(10,2)",
          "scale": 2
        },
        {
          "name": "charge_date",
          "logical_type": "date",
          "nullable": false,
          "primary_key": false,
          "sqlite_type": "TEXT",
          "mysql_type": "date"
        },
        {
          "name": "created_at",
          "logical_type": "datetime",
          "nullable": false,
          "primary_key": false,
          "sqlite_type": "TEXT",
          "mysql_type": "datetime",
          "default_sql": "CURRENT_TIMESTAMP"
        },
        {
          "name": "updated_at",
          "logical_type": "datetime",
          "nullable": false,
          "primary_key": false,
          "sqlite_type": "TEXT",
          "mysql_type": "datetime",
          "default_sql": "CURRENT_TIMESTAMP"
        },
        {
          "name": "processing_fee",
          "logical_type": "decimal",
          "nullable": false,
          "primary_key": false,
          "sqlite_type": "REAL",
          "mysql_type": "decimal(10,2)",
          "scale": 2,
          "default_sql": "0.00"
        },
        {
          "name": "payment_method",
          "logical_type": "text",
          "nullable": true,
          "primary_key": false,
          "sqlite_type": "TEXT",
          "mysql_type": "varchar(20)"
        }
      ],
      "foreign_keys": [
        {
          "columns": [
            "financial_record_id"
          ],
          "ref_table": "financial_records",
          "ref_columns": [
            "id"
          ]
        }
      ],
      "indexes": [
        {
          "name": "idx_financial_items_record_id",
          "columns": [
            "financial_record_id"
          ],
          "unique": false
        }
      ]
    },
    {
      "name": "material_images",
      "replication_order": 13,
      "columns": [
        {
          "name": "id",
          "logical_type": "integer",
          "nullable": false,
          "primary_key": true,
          "sqlite_type": "INTEGER",
          "mysql_type": "int(11)"
        },
        {
          "name": "material_id",
          "logical_type": "integer",
          "nullable": true,
          "primary_key": false,
          "sqlite_type": "INTEGER",
          "mysql_type": "int(11)",
          "references": "patient_materials.id"
        },
        {
          "name": "image_data",
          "logical_type": "blob",
          "nullable": false,
          "replica_nullable": true,
          "primary_key": false,
          "sqlite_type": "BLOB",
          "mysql_type": "longblob"
        },
        {
          "name": "thumbnail_data",
          "logical_type": "blob",
          "nullable": true,
          "primary_key": false,
          "sqlite_type": "BLOB",
          "mysql_type": "longblob"
        },
        {
          "name": "image_type",
          "logical_type": "text",
          "nullable": false,
          "primary_key": false,
          "sqlite_type": "TEXT",
          "mysql_type": "varchar(255)"
        },
        {
          "name": "file_size",
          "logical_type": "integer",
          "nullable": true,
          "primary_key": false,
          "sqlite_type": "INTEGER",
          "mysql_type": "int(11)"
        },
        {
          "name": "thumbnail_size",
          "logical_type": "integer",
          "nullable": true,
          "primary_key": false,
          "sqlite_type": "INTEGER",
          "mysql_type": "int(11)"
        },
        {
          "name": "original_name",
          "logical_type": "text",
          "nullable": true,
          "primary_key": false,
          "sqlite_type": "TEXT",
          "mysql_type": "varchar(255)"
        },
        {
          "name": "created_at",
          "logical_type": "datetime",
          "nullable": false,
          "primary_key": false,
          "sqlite_type": "TEXT",
          "mysql_type": "datetime",
          "default_sql": "CURRENT_TIMESTAMP"
        },
        {
          "name": "has_thumbnail",
          "logical_type": "integer",
          "nullable": true,
          "primary_key": false,
          "sqlite_type": "INTEGER",
          "mysql_type": "int(11)"
        },
        {
          "name": "image_path",
          "logical_type": "text",
          "nullable": true,
          "primary_key": false,
          "sqlite_type": "TEXT",
          "mysql_type": "varchar(255)"
        }
      ],
      "foreign_keys": [
        {
          "columns": [
            "material_id"
          ],
          "ref_table": "patient_materials",
          "ref_columns": [
            "id"
          ]
        }
      ],
      "indexes": [
        {
          "name": "idx_material_images_material_id",
          "columns": [
            "material_id"
          ],
          "unique": false
        }
      ]
    },
    {
      "name": "ai_provider_settings",
      "replication_order": 14,
      "columns": [
        {
          "name": "id",
          "logical_type": "integer",
          "nullable": false,
          "primary_key": true,
          "sqlite_type": "INTEGER",
          "mysql_type": "int(11)"
        },
        {
          "name": "account_user_id",
          "logical_type": "integer",
          "nullable": false,
          "primary_key": false,
          "sqlite_type": "INTEGER",
          "mysql_type": "int(11)"
        },
        {
          "name": "device_id",
          "logical_type": "text",
          "nullable": false,
          "primary_key": false,
          "sqlite_type": "TEXT",
          "mysql_type": "char(32)"
        },
        {
          "name": "database_uuid",
          "logical_type": "text",
          "nullable": false,
          "primary_key": false,
          "sqlite_type": "TEXT",
          "mysql_type": "char(32)"
        },
        {
          "name": "provider_name",
          "logical_type": "text",
          "nullable": false,
          "primary_key": false,
          "sqlite_type": "TEXT",
          "mysql_type": "varchar(32)"
        },
        {
          "name": "base_url",
          "logical_type": "text",
          "nullable": false,
          "primary_key": false,
          "sqlite_type": "TEXT",
          "mysql_type": "varchar(255)"
        },
        {
          "name": "model_id",
          "logical_type": "text",
          "nullable": false,
          "primary_key": false,
          "sqlite_type": "TEXT",
          "mysql_type": "varchar(64)"
        },
        {
          "name": "key_ciphertext",
          "logical_type": "text",
          "nullable": false,
          "primary_key": false,
          "sqlite_type": "TEXT",
          "mysql_type": "text"
        },
        {
          "name": "key_nonce",
          "logical_type": "text",
          "nullable": false,
          "primary_key": false,
          "sqlite_type": "TEXT",
          "mysql_type": "varchar(64)"
        },
        {
          "name": "encryption_version",
          "logical_type": "integer",
          "nullable": false,
          "primary_key": false,
          "sqlite_type": "INTEGER",
          "mysql_type": "int(11)"
        },
        {
          "name": "key_hint",
          "logical_type": "text",
          "nullable": true,
          "primary_key": false,
          "sqlite_type": "TEXT",
          "mysql_type": "varchar(8)"
        },
        {
          "name": "created_at",
          "logical_type": "datetime",
          "nullable": false,
          "primary_key": false,
          "sqlite_type": "TEXT",
          "mysql_type": "datetime"
        },
        {
          "name": "updated_at",
          "logical_type": "datetime",
          "nullable": false,
          "primary_key": false,
          "sqlite_type": "TEXT",
          "mysql_type": "datetime"
        }
      ],
      "foreign_keys": [],
      "indexes": [
        {
          "name": "uk_ai_provider_account_device",
          "columns": [
            "account_user_id",
            "device_id"
          ],
          "unique": true
        }
      ]
    }
  ]
}
''';
