# AutoDL PPO 训练归档（2026-12-11）

本目录保存了服务器 `/root/autodl-tmp/bird` 上本次训练的模型、日志、TensorBoard 事件、monitor 记录，以及当时使用的 `rl_lab` 脚本快照。

## 训练记录

- 命令：`python -u rl_lab/lesson02_train_ppo.py --n-envs 12 --timesteps 5000000`
- 模型：`server_snapshot/models/ppo_heli_32x32.zip`
- 训练耗时：3143.7 秒（约 52 分 24 秒）
- 日志最后记录：5,001,216 timesteps，约 1,593 FPS
- PPO 训练日志中的最后 `ep_rew_mean`：约 1,120；`explained_variance`：0.327
- 5 局确定性评估：平均得分 1473.80，最高 3000.0

## 五局评估

| 局数 | 得分 | 飞行距离 |
|---:|---:|---:|
| 1 | 1389 | 5560 |
| 2 | 3000 | 12000 |
| 3 | 326 | 1308 |
| 4 | 1659 | 6640 |
| 5 | 995 | 3984 |

第二局达到评估上限 3000 步。得分波动较大；后续可用更多随机种子评估稳定性。

## 文件

- `train.log`：完整训练与评估终端日志。
- `server_snapshot/models/ppo_heli_32x32.zip`：训练得到的 Stable-Baselines3 PPO 模型。
- `server_snapshot/logs/monitor.csv`：向量环境回合监控数据。
- `server_snapshot/logs/tensorboard/`：TensorBoard 事件文件。
- `server_snapshot/`：服务器上的 `rl_lab` 代码快照，便于复现本次运行。

此归档不包含 SSH 凭据。FPGA 游戏内核是后续 Step 4；该 PPO ZIP 还需要后续定点量化和推理逻辑才能部署到 FPGA。
