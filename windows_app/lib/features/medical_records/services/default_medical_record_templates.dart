import '../../../models/medical_record_template.dart';

// 与 Android 现有预设清单保持一致，不包含患者数据。
class DefaultMedicalRecordTemplates {
  /// 获取默认的牙科疾病模板数据
  static List<MedicalRecordTemplate> getDentalDiseaseTemplates() {
    final List<MedicalRecordTemplate> templates = [];
    int sortOrder = 0;

    const Map<String, List<String>> dentalDiseases = {
      '龋齿': ['浅龋', '中龋', '深龋', '猛性龋', '继发龋', '根面龋'],
      '牙缺损': ['楔状缺损', '磨损', '酸蚀', '外伤性缺损', '发育缺陷'],
      '牙结石': ['龈上结石', '龈下结石', '轻度', '中度', '重度'],
      '牙松动': ['I度松动', 'II度松动', 'III度松动'],
      '牙缺损修复': ['充填', '嵌体', '贴面', '冠修复', '桩核冠'],
      '牙周病': ['牙龈炎', '轻度牙周炎', '中度牙周炎', '重度牙周炎', '侵袭性牙周炎'],
      '正畸': ['牙列不齐', '咬合不正', '间隙', '拥挤', '深覆盖', '深覆合', '开合', '反合'],
      '牙髓病': ['牙髓炎', '牙髓坏死', '牙髓钙化', '牙髓息肉'],
      '根尖周病': ['急性根尖周炎', '慢性根尖周炎', '根尖囊肿', '根尖肉芽肿'],
      '口腔黏膜病': ['口疮', '白斑', '扁平苔藓', '口干症'],
      '颞下颌关节病': ['关节盘移位', '关节炎', '关节强直', '关节弹响'],
      '牙外伤': ['牙震荡', '牙脱位', '牙折', '牙槽骨骨折'],
    };

    for (final entry in dentalDiseases.entries) {
      final mainType = entry.key;
      final subTypes = entry.value;
      // 添加主疾病类型
      templates.add(
        MedicalRecordTemplate(
          category: MedicalRecordTemplateCategory.dentalDisease,
          name: mainType,
          description: '牙科疾病：$mainType',
          sortOrder: sortOrder++,
        ),
      );

      // 添加子类型
      for (String subType in subTypes) {
        templates.add(
          MedicalRecordTemplate(
            category: MedicalRecordTemplateCategory.dentalDisease,
            name: subType,
            parentName: mainType,
            description: '$mainType的子类型：$subType',
            sortOrder: sortOrder++,
          ),
        );
      }
    }

    return templates;
  }

  /// 获取默认的全身疾病模板数据
  static List<MedicalRecordTemplate> getSystemicDiseaseTemplates() {
    final List<MedicalRecordTemplate> templates = [];
    int sortOrder = 0;

    const Map<String, List<String>> systemicDiseases = {
      '心脏病': ['冠心病', '心律不齐', '心肌病', '先天性心脏病', '心脏瓣膜病', '心力衰竭'],
      '高血压': ['轻度高血压', '中度高血压', '重度高血压', '继发性高血压'],
      '糖尿病': ['1型糖尿病', '2型糖尿病', '妊娠糖尿病', '糖尿病前期'],
      '传染病': ['乙肝', '丙肝', '结核', 'HIV', '梅毒', '新冠肺炎'],
      '血液病': ['贫血', '血小板减少', '凝血功能异常', '白血病', '淋巴瘤'],
      '呼吸系统疾病': ['哮喘', '慢性阻塞性肺病', '肺炎', '肺结核', '肺癌'],
      '消化系统疾病': ['胃炎', '胃溃疡', '肝炎', '肝硬化', '胆囊炎', '肠炎'],
      '内分泌疾病': ['甲亢', '甲减', '甲状腺结节', '肾上腺疾病', '垂体疾病'],
      '肾脏疾病': ['慢性肾炎', '肾功能不全', '肾结石', '肾囊肿'],
      '神经系统疾病': ['癫痫', '帕金森病', '脑卒中', '偏头痛', '神经痛'],
      '精神疾病': ['抑郁症', '焦虑症', '双相情感障碍', '精神分裂症'],
      '骨关节疾病': ['关节炎', '骨质疏松', '腰椎间盘突出', '颈椎病'],
    };

    for (final entry in systemicDiseases.entries) {
      final mainType = entry.key;
      final subTypes = entry.value;
      // 添加主疾病类型
      templates.add(
        MedicalRecordTemplate(
          category: MedicalRecordTemplateCategory.systemicDisease,
          name: mainType,
          description: '全身疾病：$mainType',
          sortOrder: sortOrder++,
        ),
      );

      // 添加子类型
      for (String subType in subTypes) {
        templates.add(
          MedicalRecordTemplate(
            category: MedicalRecordTemplateCategory.systemicDisease,
            name: subType,
            parentName: mainType,
            description: '$mainType的子类型：$subType',
            sortOrder: sortOrder++,
          ),
        );
      }
    }

    return templates;
  }

  /// 获取默认的过敏类型模板数据
  static List<MedicalRecordTemplate> getAllergyTemplates() {
    final List<MedicalRecordTemplate> templates = [];
    int sortOrder = 0;

    const Map<String, List<String>> allergies = {
      '药物过敏': [
        '青霉素',
        '头孢菌素',
        '磺胺类',
        '阿司匹林',
        '布洛芬',
        '利多卡因',
        '普鲁卡因',
        '碘伏',
        '碘酊',
        '氯己定',
        '甲硝唑',
        '红霉素',
        '四环素',
        '庆大霉素',
        '地塞米松',
        '氢化可的松',
      ],
      '食物过敏': [
        '海鲜',
        '虾蟹',
        '鱼类',
        '牛奶',
        '鸡蛋',
        '花生',
        '坚果',
        '大豆',
        '小麦',
        '芝麻',
        '水果',
        '蔬菜',
        '蜂蜜',
        '巧克力',
      ],
      '材料过敏': [
        '乳胶',
        '金属',
        '镍',
        '铬',
        '钴',
        '汞',
        '银汞合金',
        '复合树脂',
        '印模材料',
        '粘接剂',
        '漂白剂',
        '橡胶',
        '塑料',
      ],
      '环境过敏': [
        '花粉',
        '尘螨',
        '霉菌',
        '动物毛发',
        '化妆品',
        '香水',
        '洗涤剂',
        '消毒剂',
        '紫外线',
        '冷热刺激',
      ],
    };

    for (final entry in allergies.entries) {
      final mainType = entry.key;
      final subTypes = entry.value;
      // 添加主过敏类型
      templates.add(
        MedicalRecordTemplate(
          category: MedicalRecordTemplateCategory.allergy,
          name: mainType,
          description: '过敏类型：$mainType',
          sortOrder: sortOrder++,
        ),
      );

      // 添加具体过敏原
      for (String subType in subTypes) {
        templates.add(
          MedicalRecordTemplate(
            category: MedicalRecordTemplateCategory.allergy,
            name: subType,
            parentName: mainType,
            description: '$mainType的具体过敏原：$subType',
            sortOrder: sortOrder++,
          ),
        );
      }
    }

    return templates;
  }

  /// 获取所有默认模板数据
  static List<MedicalRecordTemplate> getAllDefaultTemplates() {
    final List<MedicalRecordTemplate> allTemplates = [];
    allTemplates.addAll(getDentalDiseaseTemplates());
    allTemplates.addAll(getSystemicDiseaseTemplates());
    allTemplates.addAll(getAllergyTemplates());
    return allTemplates;
  }
}
