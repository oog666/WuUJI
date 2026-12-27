import abilityTest from './Ability.test';
import backupFaultInjectionTest from './BackupFaultInjection.test';
import deletionRecoveryTest from './DeletionRecovery.test';

export default function testsuite() {
  abilityTest();
  backupFaultInjectionTest();
  deletionRecoveryTest();
}