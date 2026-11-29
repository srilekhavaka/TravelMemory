pipeline {
  agent { label 'travelmemory-srilekha' }

  options {
    timestamps()
    timeout(time: 40, unit: 'MINUTES')
    buildDiscarder(logRotator(numToKeepStr: '15'))
    disableConcurrentBuilds()
  }

  parameters {
    string(name: 'IMAGE_TAG', defaultValue: '', description: 'Tag pushed by CI, e.g. 42-a1b2c3d')
    choice(name: 'DEPLOY_TARGET', choices: ['ec2', 'ecs', 'both'], description: 'Where to deploy')
    booleanParam(name: 'SEED_DATA', defaultValue: false, description: 'Add a sample trip (first EC2 deploy)')
    booleanParam(name: 'RUN_SMOKE', defaultValue: true, description: 'Run smoke tests after deploy')
  }

  environment {
    AWS_REGION    = 'ap-south-1'
    ACCOUNT_ID    = '550959117043'
    REGISTRY      = "${ACCOUNT_ID}.dkr.ecr.${AWS_REGION}.amazonaws.com"
    BACKEND_REPO  = 'travelmemory-backend'
    FRONTEND_REPO = 'travelmemory-frontend'
    APP_IP        = '65.1.101.173'
    ALB_DNS       = 'travelmemory-alb-486761435.ap-south-1.elb.amazonaws.com'
    IMAGE_TAG     = "${params.IMAGE_TAG}"
  }

  stages {
    stage('Checkout') {
      steps {
        checkout scm
      }
    }

    stage('Validate') {
      steps {
        script { if (!params.IMAGE_TAG?.trim()) { error 'IMAGE_TAG is required' } }
        withCredentials([aws(credentialsId: 'aws-srilekha',
                             accessKeyVariable: 'AWS_ACCESS_KEY_ID',
                             secretKeyVariable: 'AWS_SECRET_ACCESS_KEY')]) {
          sh 'aws ecr describe-images --repository-name $BACKEND_REPO --image-ids imageTag=$IMAGE_TAG > /dev/null'
          sh 'aws ecr describe-images --repository-name $FRONTEND_REPO --image-ids imageTag=$IMAGE_TAG > /dev/null'
        }
      }
    }

    stage('SSH check') {
      when { expression { params.DEPLOY_TARGET in ['ec2', 'both'] } }
      steps {
        sshagent(credentials: ['app-pem-srilekha']) {
          sh 'ssh -o StrictHostKeyChecking=yes ubuntu@$APP_IP "hostname && docker ps"'
        }
      }
    }

    stage('Deploy to EC2') {
      when { expression { params.DEPLOY_TARGET in ['ec2', 'both'] } }
      steps {
        sh '''
          umask 077
          printf 'REGISTRY=%s\nIMAGE_TAG=%s\nCORS_ORIGIN=http://%s\n' "$REGISTRY" "$IMAGE_TAG" "$APP_IP" > .env
        '''
        sshagent(credentials: ['app-pem-srilekha']) {
          sh '''
            scp -o StrictHostKeyChecking=yes deploy/docker-compose.prod.yml deploy/gateway.conf .env ubuntu@$APP_IP:/opt/travelmemory/
            ssh -o StrictHostKeyChecking=yes ubuntu@$APP_IP "cd /opt/travelmemory && chmod 600 .env && \
              aws ecr get-login-password --region $AWS_REGION | docker login -u AWS --password-stdin $REGISTRY && \
              docker compose -f docker-compose.prod.yml pull && \
              docker compose -f docker-compose.prod.yml up -d --remove-orphans && \
              docker image prune -f"
          '''
        }
      }
    }

    stage('Smoke test EC2') {
      when { allOf { expression { params.RUN_SMOKE }; expression { params.DEPLOY_TARGET in ['ec2', 'both'] } } }
      steps {
        sh '''
          for i in $(seq 1 12); do
            curl -fsS http://$APP_IP/health && echo " API OK" && exit 0
            sleep 5
          done
          echo "Smoke test failed"; exit 1
        '''
      }
    }

    stage('Seed sample data') {
      when { allOf { expression { params.SEED_DATA }; expression { params.DEPLOY_TARGET != 'ecs' } } }
      steps {
        sh '''
          curl -fsS -X POST http://$APP_IP/trip -H 'Content-Type: application/json' -d '{
            "tripName": "Incredible India", "startDateOfJourney": "2022-03-19", "endDateOfJourney": "2022-03-27",
            "placesVisited": "Delhi, Jaipur, Mumbai", "totalCost": 80000, "tripType": "leisure",
            "shortDescription": "A rich mix of culture and food.", "featured": true }'
        '''
      }
    }

    stage('Approve production') {
      when { expression { params.DEPLOY_TARGET in ['ecs', 'both'] } }
      steps {
        timeout(time: 15, unit: 'MINUTES') {
          input message: "Deploy ${params.IMAGE_TAG} to ECS production?", ok: 'Deploy'
        }
      }
    }

    stage('Deploy to ECS') {
      when { expression { params.DEPLOY_TARGET in ['ecs', 'both'] } }
      steps {
        withCredentials([aws(credentialsId: 'aws-srilekha',
                             accessKeyVariable: 'AWS_ACCESS_KEY_ID',
                             secretKeyVariable: 'AWS_SECRET_ACCESS_KEY')]) {
          sh './deploy/ecs-deploy.sh tm-backend  travelmemory-backend  backend  travelmemory-backend'
          sh './deploy/ecs-deploy.sh tm-frontend travelmemory-frontend frontend travelmemory-frontend'
        }
      }
    }

    stage('Smoke test ECS') {
      when { allOf { expression { params.RUN_SMOKE }; expression { params.DEPLOY_TARGET in ['ecs', 'both'] } } }
      steps {
        sh 'curl -fsS http://$ALB_DNS/trip > /dev/null && echo "API via ALB OK"'
        sh 'curl -fsS http://$ALB_DNS/ | grep -q "<div id=\\"root\\">" && echo "Frontend OK"'
      }
    }
  }

  post {
    success  { echo "Released ${params.IMAGE_TAG} to ${params.DEPLOY_TARGET}" }
    unstable { echo 'Deployed, but a check reported warnings - read the log' }
    aborted  { echo 'Approval rejected or timed out - nothing was deployed to ECS' }
    failure {
      script {
        if (params.DEPLOY_TARGET in ['ecs', 'both']) {
          withCredentials([aws(credentialsId: 'aws-srilekha',
                               accessKeyVariable: 'AWS_ACCESS_KEY_ID',
                               secretKeyVariable: 'AWS_SECRET_ACCESS_KEY')]) {
            sh '''
              for f in prev-*.txt; do
                [ -f "$f" ] || continue
                svc=${f#prev-}; svc=${svc%.txt}
                aws ecs update-service --cluster travelmemory-cluster --service "$svc" \
                  --task-definition "$(cat "$f")" > /dev/null
                echo "Rolled back $svc"
              done
            '''
          }
        }
      }
    }
    cleanup {
      sh 'rm -f .env'
      sh 'docker logout $REGISTRY || true'
      cleanWs(deleteDirs: true, notFailBuild: true)
    }
  }
}
