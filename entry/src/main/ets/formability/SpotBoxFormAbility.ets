import { FormExtensionAbility, formBindingData } from '@kit.FormKit';
import { Want } from '@kit.AbilityKit';
import { FormSyncService } from '../services/FormSyncService';
import { SpotBoxRepository } from '../data/SpotBoxRepository';
import { dimensionFromFormParam, normalizeFormName } from '../common/FormMatrixRules';

export default class SpotBoxFormAbility extends FormExtensionAbility {
  onAddForm(want: Want): formBindingData.FormBindingData {
    const params = want.parameters;
    const id = params?.['ohos.extra.param.key.form_identity'];
    const formId = typeof id === 'string' || typeof id === 'number' ? String(id) : '';
    const dimension = dimensionFromFormParam(params?.['ohos.extra.param.key.form_dimension']);
    const raw = params?.['ohos.extra.param.key.form_name'] ?? params?.['form_name'];
    const name = normalizeFormName(typeof raw === 'string' ? raw : '');
    if (formId) {
      SpotBoxRepository.saveFormBinding(this.context, formId, dimension, name)
        .then(() => this.onUpdateForm(formId)).catch(() => console.warn('卡片绑定保存失败'));
    }
    return formBindingData.createFormBindingData(FormSyncService.initial(name, dimension));
  }

  onUpdateForm(formId: string): void {
    FormSyncService.refreshSingleForm(this.context, formId);
  }

  onRemoveForm(formId: string): void {
    SpotBoxRepository.removeFormBinding(this.context, formId).catch(() => console.warn('卡片移除失败'));
  }

  onFormEvent(formId: string, message: string): void {
    this.onUpdateForm(formId);
  }
}
