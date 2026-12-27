import { camera, cameraPicker } from '@kit.CameraKit';
import { photoAccessHelper } from '@kit.MediaLibraryKit';
import { fileUri } from '@kit.CoreFileKit';
import { AppColors, BackupLimits, CategoryCatalog } from '../common/Constants';
import { ThemePalette } from '../common/ThemeCatalog';
import { FeatureGate, FeatureKeys } from '../common/FeatureGate';
import { DateUtil } from '../common/DateUtil';
import { IdUtil } from '../common/IdUtil';
import { Motion } from '../common/Motion';
import { PageEntryGate } from '../common/PageEntryGate';
import { CategoryEntity, RouteParams, StickerProcessResult } from '../common/Types';
import { IntakeSession, intakeRenderKey, IntakeDraft, remainingQuota, readyDrafts, summarizeDrafts, draftName } from '../common/BatchIntakeRules';
import { defaultStickerStyle } from '../common/StickerStyleRules';
import { StickerPipelineService as Pipeline } from '../services/StickerPipelineService';
import { ExpiryOcrService } from '../services/ExpiryOcrService';
import { ExpirySyncCoordinator } from '../services/ExpirySyncCoordinator';
import { SpotBoxRepository as Repo } from '../data/SpotBoxRepository';
import { PrivacyLockOverlay } from '../components/PrivacyLockOverlay';

class Task {
  row: IntakeDraft = new IntakeDraft();
  uri: string = '';
  temp: string = '';
  multi: boolean = false;
}

@Entry
@Component
struct BatchIntakePage {
  @StorageProp('themeRev') themeRev: number = 0;
  @StorageProp('safeTopVp') top: number = 0;
  @StorageProp('safeBottomVp') bottom: number = 0;
  @StorageProp('privacyCovered') covered: boolean = false;
  @State unlockKeys: string[] = [];
  @State rows: IntakeDraft[] = [];
  @State categories: string[] = CategoryCatalog.ALL;
  @State choices: IntakeDraft[] = [];
  @State message: string = '';
  @State running: boolean = false;
  @State saving: boolean = false;
  @State needsReview: boolean = false;
  @State picking: boolean = false;
  @State shooting: boolean = false;
  @State panorama: boolean = false;
  @State allowed: boolean = false;
  @State ocr: boolean = true;
  private boxId: string = '';
  private gate: PageEntryGate = new PageEntryGate();
  private jobs: Task[] = [];
  private session: IntakeSession = new IntakeSession();
  private disposed: boolean = false;

  private colors(): ThemePalette {
    return AppColors.forRevision(this.themeRev);
  }

  aboutToAppear(): void {
    const params = (this.getUIContext().getRouter().getParams() ?? {}) as RouteParams;
    this.boxId = params.boxId ?? '';
    this.gate.begin(Motion.pageEnterSettleMs());
    this.check();
  }

  private async check(): Promise<void> {
    const ctx = this.getUIContext().getHostContext();
    try {
      await this.gate.wait();
      if (ctx && !this.disposed) {
        const box = await Repo.getBox(ctx, this.boxId);
        const space = box ? await Repo.getSpace(ctx, box.spaceId) : null;
        const keys: string[] = [];
        if (box?.isLocked === 1) keys.push('box:' + box.id);
        if (space?.isLocked === 1) keys.push('space:' + space.id);
        if (this.disposed) return;
        this.unlockKeys = keys;
        if (keys.length) AppStorage.setOrCreate('privateRoute', true);
        const allowed = await Repo.canIntake(ctx, this.boxId);
        const categories = await Repo.listCategories(ctx);
        if (this.disposed) return;
        this.allowed = allowed;
        if (categories.length) this.categories = categories.map((c: CategoryEntity) => c.name);
      }
    } catch { if (this.disposed) return; this.allowed = false; }
    if (!this.allowed) this.message = '请返回并重新解锁收纳盒';
  }

  aboutToDisappear(): void {
    this.disposed = true;
    this.gate.cancel();
    this.stop();
  }

  onBackPress(): boolean {
    if (this.covered || this.saving) return true;
    this.stop();
    return false;
  }

  private discard(row: IntakeDraft): void {
    Pipeline.discardStagedFiles([row.png, row.jpeg]);
  }

  private stop(): void {
    this.session.cancel();
    this.session = new IntakeSession();
    for (const job of this.jobs) Pipeline.discardStagedFiles([job.temp]);
    this.jobs = [];
    for (const row of this.rows.concat(this.choices)) this.discard(row);
    this.rows = [];
    this.choices = [];
    this.shooting = false;
    this.panorama = false;
    this.message = '队列已清空';
  }

  private adopt(row: IntakeDraft, result: StickerProcessResult): void {
    row.png = result.stagedStickerPath ?? '';
    row.jpeg = result.stagedSourcePath ?? '';
    row.fallback = result.isFallback ? 1 : 0;
    row.style = result.styleJson ?? '';
  }

  private enqueue(uri: string, temp: string, multi: boolean, row: IntakeDraft = new IntakeDraft()): void {
    const task = new Task();
    task.uri = uri;
    task.temp = temp;
    task.multi = multi;
    task.row = row;
    if (!row.id) row.id = IdUtil.uuid();
    if (!multi) this.rows = this.rows.concat([row]);
    else this.panorama = true;
    this.jobs.push(task);
  }

  private async pick(cameraMode: boolean, multi: boolean): Promise<void> {
    const ctx = this.getUIContext().getHostContext();
    const quota = remainingQuota(this.rows.length);
    if (this.needsReview || this.disposed || !this.allowed || this.covered || !ctx || !quota || this.picking || this.panorama || this.saving) return;
    const session = this.session;
    this.picking = true;
    let temp = '';
    try {
      let uris: string[] = [];
      if (cameraMode) {
        temp = Pipeline.createCameraTarget(ctx);
        const profile: cameraPicker.PickerProfile = {
          cameraPosition: camera.CameraPosition.CAMERA_POSITION_BACK, saveUri: fileUri.getUriFromPath(temp)
        };
        const photo = await cameraPicker.pick(ctx, [cameraPicker.PickerMediaType.PHOTO], profile);
        if (photo.resultUri) uris.push(photo.resultUri);
      } else {
        const picker = new photoAccessHelper.PhotoViewPicker();
        const options: photoAccessHelper.PhotoSelectOptions = {
          MIMEType: photoAccessHelper.PhotoViewMIMETypes.IMAGE_TYPE, maxSelectNumber: multi ? 1 : quota
        };
        uris = (await picker.select(options)).photoUris;
      }
      if (!session.active() || !uris.length) return;
      this.message = '';
      this.shooting = cameraMode && !multi;
      for (const uri of uris.slice(0, multi ? 1 : quota)) {
        this.enqueue(uri, temp, multi);
        temp = '';
      }
      this.drain();
    } catch { if (session.active()) this.message = '未能取得图片，请重试'; }
    finally {
      Pipeline.discardStagedFiles([temp]);
      if (!this.disposed) this.picking = false;
    }
  }

  private async drain(): Promise<void> {
    const ctx = this.getUIContext().getHostContext();
    if (!ctx || this.running) return;
    this.running = true;
    const session = this.session;
    try {
      while (this.jobs.length && session.active()) {
        const task = this.jobs.shift() as Task;
        const row = task.row;
        try {
          if (task.multi) {
            const result = await Pipeline.segmentMultipleToStage(ctx, task.uri, defaultStickerStyle(),
              remainingQuota(this.rows.length), session);
            const choices: IntakeDraft[] = [];
            for (const part of result.items) {
              const choice = new IntakeDraft();
              choice.id = IdUtil.uuid();
              this.adopt(choice, part);
              if (session.active()) choices.push(choice);
              else this.discard(choice);
            }
            if (!session.active()) break;
            this.message = result.message;
            this.choices = choices;
            this.panorama = choices.length > 0;
          } else {
            if (!row.png) this.adopt(row, await Pipeline.processImageToStage(ctx, task.uri, defaultStickerStyle(), session));
            if (!session.active()) break;
            if (this.ocr && FeatureGate.isEnabled(FeatureKeys.OCR_V2)) {
              const info = await ExpiryOcrService.recognizeFromUri(row.jpeg, session);
              if (!session.active()) break;
              row.names = info.candidateNames ?? [];
              row.expiryDate = info.timestamp;
            }
            row.status = '就绪';
          }
        } catch {
          if (!session.active()) break;
          row.status = '失败';
          this.discard(row);
          if (task.multi) this.panorama = false;
          this.message = '图片处理失败，请移除后重新选择';
        } finally {
          Pipeline.discardStagedFiles([task.temp]);
          if (!session.active()) this.discard(row);
          else this.rows = this.rows.slice();
        }
      }
    } finally {
      if (!this.disposed) this.running = false;
      if (this.jobs.length && !this.disposed) this.drain();
    }
  }

  private confirmChoices(): void {
    for (const row of this.choices) {
      if (row.selected) this.enqueue('', '', false, row);
      else this.discard(row);
    }
    this.choices = [];
    this.panorama = false;
    this.message = '';
    this.drain();
  }

  private remove(row: IntakeDraft): void {
    this.discard(row);
    this.rows = this.rows.filter((r: IntakeDraft) => r.id !== row.id);
  }

  private async save(): Promise<void> {
    const ctx = this.getUIContext().getHostContext();
    if (this.disposed || !this.allowed || this.covered || !ctx || this.needsReview || this.running || this.saving || this.panorama || this.picking || !this.rows.length ||
      readyDrafts(this.rows).length !== this.rows.length) return;
    this.saving = true;
    try {
      await Repo.insertItemsBatch(ctx, this.boxId, this.rows, this.session);
    } catch (err) {
      if (this.disposed) return;
      this.needsReview = this.session.needsReview();
      this.message = err instanceof Error ? err.message : '保存失败，请重试';
      this.saving = false;
      return;
    }
    ExpirySyncCoordinator.syncAll(ctx);
    if (this.disposed) return;
    this.stop();
    this.getUIContext().getRouter().back();
  }

  build() {
    Stack() {
      Column({ space: 10 }) {
        Row() {
          Button('返回').fontSize(13).margin(2).fontColor(this.colors().PRIMARY_DEEP).backgroundColor(this.colors().PRIMARY_SOFT).onClick(() => { if (!this.onBackPress()) this.getUIContext().getRouter().back(); })
          Text('批量入库 · ' + this.rows.length + '/20').fontSize(19).fontWeight(FontWeight.Bold)
            .fontColor(this.colors().TEXT_MAIN).layoutWeight(1).textAlign(TextAlign.Center)
          Button('停止队列').fontSize(13).margin(2).fontColor(this.colors().PRIMARY_DEEP).backgroundColor(this.colors().PRIMARY_SOFT).enabled(!this.needsReview && !this.saving).onClick(() => this.stop())
        }
        if (this.allowed) {
          Flex({ wrap: FlexWrap.Wrap, justifyContent: FlexAlign.Center }) {
            Button(this.shooting ? '继续连拍' : '连拍').fontSize(13).margin(2).fontColor(this.colors().PRIMARY_DEEP).backgroundColor(this.colors().PRIMARY_SOFT).onClick(() => this.pick(true, false))
            if (this.shooting) {
              Button('完成拍摄').fontSize(13).margin(2).fontColor(this.colors().PRIMARY_DEEP).backgroundColor(this.colors().PRIMARY_SOFT).onClick(() => { this.shooting = false; })
            } else {
              Button('相册多选').fontSize(13).margin(2).fontColor(this.colors().PRIMARY_DEEP).backgroundColor(this.colors().PRIMARY_SOFT).onClick(() => this.pick(false, false))
              if (FeatureGate.isEnabled(FeatureKeys.MULTI_SUBJECT_CUT) && this.rows.length <= 18) {
                Button('一图多物 · 拍照').fontSize(13).margin(2).fontColor(this.colors().PRIMARY_DEEP).backgroundColor(this.colors().PRIMARY_SOFT).onClick(() => this.pick(true, true))
                Button('一图多物 · 选图').fontSize(13).margin(2).fontColor(this.colors().PRIMARY_DEEP).backgroundColor(this.colors().PRIMARY_SOFT).onClick(() => this.pick(false, true))
              }
            }
          }.enabled(!this.needsReview && !this.picking && !this.panorama && !this.saving && (this.shooting || this.rows.length < 20))
          Row({ space: 8 }) {
            Text('离线识别品名与效期').fontColor(this.colors().TEXT_SUB).fontSize(14)
            Toggle({ type: ToggleType.Switch, isOn: this.ocr }).selectedColor(this.colors().PRIMARY)
              .onChange((v: boolean) => { this.ocr = v; })
            Blank()
            Text('就绪 ' + summarizeDrafts(this.rows).ready + ' · 失败 ' + summarizeDrafts(this.rows).failed)
              .fontSize(13).fontColor(this.colors().TEXT_SUB)
          }.width('100%')
          Progress({ value: this.rows.length - summarizeDrafts(this.rows).pending,
            total: Math.max(1, this.rows.length), type: ProgressType.Linear }).color(this.colors().PRIMARY)
        }
        Text(this.message || (this.running ? '正在处理…' : '核对名称和日期后入库'))
          .fontColor(this.colors().TEXT_SUB).fontSize(14)
        Scroll() {
          Column({ space: 10 }) {
            if (this.choices.length) {
              ForEach(this.choices, (r: IntakeDraft) => {
                Row() {
                  Image('file://' + r.png).width(110).height(110)
                  Checkbox().select(r.selected).selectedColor(this.colors().PRIMARY)
                    .onChange((v: boolean) => { r.selected = v; this.choices = this.choices.slice(); })
                }.width('100%').justifyContent(FlexAlign.SpaceAround).backgroundColor(this.colors().CARD_BG).borderRadius(18)
              }, (r: IntakeDraft) => r.id + r.png + r.selected + this.themeRev)
            } else {
              ForEach(this.rows, (r: IntakeDraft, i: number) => {
                Column({ space: 6 }) {
                  Row({ space: 8 }) {
                    if (r.png && r.status === '就绪') {
                      Image('file://' + r.png).width(72).height(72)
                      TextInput({ text: r.name, placeholder: draftName(r, i) }).layoutWeight(1)
                        .maxLength(BackupLimits.MAX_NAME_LENGTH).fontColor(this.colors().TEXT_MAIN)
                        .backgroundColor(this.colors().INPUT_BG).placeholderColor(this.colors().TEXT_AUX)
                        .onChange((s: string) => { r.name = s; })
                    } else {
                      Text(r.status).fontColor(this.colors().TEXT_SUB).layoutWeight(1)
                    }
                    if (r.status !== '等待中') {
                      Button('移除').fontSize(13).margin(2).fontColor(this.colors().PRIMARY_DEEP).backgroundColor(this.colors().PRIMARY_SOFT).onClick(() => this.remove(r))
                    }
                  }
                  if (r.status === '就绪') {
                    Flex({ wrap: FlexWrap.Wrap }) {
                      ForEach(r.names, (n: string) => {
                        Button(n).fontSize(13).margin(2).fontColor(this.colors().PRIMARY_DEEP).backgroundColor(this.colors().PRIMARY_SOFT).onClick(() => { r.name = n; r.nameRevision++; this.rows = this.rows.slice(); })
                      }, (n: string) => n + r.id + this.themeRev)
                    }
                    Flex({ wrap: FlexWrap.Wrap, alignItems: ItemAlign.Center }) {
                      Button('−').fontSize(13).margin(2).fontColor(this.colors().PRIMARY_DEEP).backgroundColor(this.colors().PRIMARY_SOFT).onClick(() => { r.quantity = Math.max(1, r.quantity - 1); this.rows = this.rows.slice(); })
                      Text(' ×' + r.quantity + ' ').fontColor(this.colors().TEXT_MAIN)
                      Button('+').fontSize(13).margin(2).fontColor(this.colors().PRIMARY_DEEP).backgroundColor(this.colors().PRIMARY_SOFT).onClick(() => {
                        r.quantity = Math.min(BackupLimits.MAX_QUANTITY, r.quantity + 1);
                        this.rows = this.rows.slice();
                      })
                      Button(r.category).fontSize(13).margin(2).fontColor(this.colors().PRIMARY_DEEP).backgroundColor(this.colors().PRIMARY_SOFT).onClick(() => {
                        const all = this.categories;
                        r.category = all[(all.indexOf(r.category) + 1) % all.length];
                        this.rows = this.rows.slice();
                      })
                      Button(r.expiryDate ? DateUtil.formatDate(r.expiryDate) : '设效期').fontSize(13).margin(2).fontColor(this.colors().PRIMARY_DEEP).backgroundColor(this.colors().PRIMARY_SOFT).onClick(() => {
                        this.getUIContext().showDatePickerDialog({ selected: new Date(r.expiryDate || Date.now()),
                          onDateAccept: (d: Date) => {
                            r.expiryDate = DateUtil.startOfDay(d.getTime());
                            this.rows = this.rows.slice();
                          } });
                      })
                      if (r.expiryDate) {
                        Button('清除').fontSize(13).margin(2).fontColor(this.colors().PRIMARY_DEEP).backgroundColor(this.colors().PRIMARY_SOFT).onClick(() => { r.expiryDate = 0; this.rows = this.rows.slice(); })
                      }
                    }
                  }
                }.width('100%').padding(12).backgroundColor(this.colors().CARD_BG).borderRadius(18)
              }, (r: IntakeDraft, i: number) => intakeRenderKey(r, i, this.themeRev))
            }
          }.width('100%').enabled(!this.needsReview && !this.saving)
        }.layoutWeight(1)
        if (this.choices.length) {
          Button('确认加入 · 未选项将移除').fontSize(13).margin(2).fontColor(this.colors().PRIMARY_DEEP).backgroundColor(this.colors().PRIMARY_SOFT).onClick(() => this.confirmChoices())
        } else {
          Button('确认入库 ' + this.rows.length + ' 件').width('100%').height(46).fontColor(this.colors().ON_PRIMARY)
            .backgroundColor(this.colors().PRIMARY).enabled(!this.needsReview && !this.running && !this.picking && !this.saving &&
              this.rows.length > 0 && readyDrafts(this.rows).length === this.rows.length).onClick(() => this.save())
        }
      }.width('100%').height('100%').padding({ left: 14, right: 14, top: this.top + 12, bottom: this.bottom + 12 })
        .backgroundColor(this.colors().PAGE_BG).visibility(this.covered ? Visibility.Hidden : Visibility.Visible)
      if (this.covered) {
        PrivacyLockOverlay({ unlockKeys: this.unlockKeys })
      }
    }
  }

  pageTransition() {
    // 转场只做位移，避免整页透明度触发离屏合成造成掉帧；退场页完整滑出屏幕，避免动画结束仍停留屏内后闪切
    PageTransitionEnter({
      type: RouteType.Push,
      duration: Motion.pageEnterDuration(),
      curve: Curve.FastOutSlowIn
    })
      .translate({ x: Motion.reduced() ? 0 : Motion.PAGE_ENTER_OFFSET_X })
    PageTransitionExit({
      type: RouteType.Push,
      duration: Motion.pageEnterDuration(),
      curve: Curve.FastOutSlowIn
    })
      .translate({ x: Motion.reduced() ? 0 : Motion.PAGE_PUSH_EXIT_OFFSET_X })
    PageTransitionExit({
      type: RouteType.Pop,
      duration: Motion.pageExitDuration(),
      curve: Curve.FastOutSlowIn
    })
      .translate({ x: Motion.reduced() ? 0 : Motion.PAGE_POP_EXIT_OFFSET_X })
    PageTransitionEnter({
      type: RouteType.Pop,
      duration: Motion.pageExitDuration(),
      curve: Curve.FastOutSlowIn
    })
      .translate({ x: Motion.reduced() ? 0 : Motion.PAGE_POP_ENTER_OFFSET_X })
  }
}
